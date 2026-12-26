package ogui

import sdl "vendor:sdl3"
import gl "vendor:OpenGL"
import stbi "vendor:stb/image"
import glm "core:math/linalg/glsl"
import ft "freetype"

import "core:fmt"
import "core:c"
import "core:math"
import "core:strings"

@(private = "file") FONT_ATLAS_WIDTH :: 1024
@(private = "file") FONT_ATLAS_HEIGHT :: 1024

Vec4 :: [4]f32
Vec2 :: [2]f32

BLACK :: Color{ 0, 0, 0, 1 }
WHITE :: Color{ 255, 255, 255, 1 }
BROWN :: Color{ 42, 26, 21, 1 }
ORANGE :: Color{ 255, 165, 0, 1}
YELLOW :: Color{ 255, 255, 0, 1}

Color :: struct {
    r: f32,
    g: f32,
    b: f32,
    a: f32,
}

Rect :: sdl.FRect

@(private = "file")
Renderer :: struct {
    id: u32,                        // Shader program id
    vao: u32,                       // Vertex Array Object
    vbo: u32,                       // Vertex Buffer Object
    ebo: u32,                       // Element Buffer Object
    uniforms: gl.Uniforms,          // Shader variables
}

Texture :: struct {
    id: u32,                        // OpenGL texture id
    width: f32,
    height: f32
}

@(private = "file")
Vertex :: struct {
    pixels: [2]f32,
    uv: [2]f32,
    color: [4]f32
}

Font :: struct {
    lib: ft.Library,
    face: ft.Face,

    scale: f32,
    size: f32,
    file_path: cstring,

    ascent: f32,                    // Distance above the baseline to the top of the tallest glyph in px
    descent: f32,                   // Distance below the baseline to the bottom of the glyph; Value is usually negative in px
    line_height: f32,               // Ascent - descent + line gap

    atlas: Glyph_Atlas,
    glyphs: map[i32]Glyph,           // Stored glyphs in atlas; Key is the codepoint

    text_verts: [dynamic]Vertex,
}

Text :: struct {
    font: ^Font,
    value: string,
    width: f32,
    height: f32,
}

@(private = "file")
Glyph :: struct {
    uv: Rect,       // Position in glyph atlas texture
    offset: Vec2,   // Offset from baseline to left/top of glyph; bearingX/Y
    advance: f32,   // Offset to advance to the next glyph on X axis
}

@(private = "file")
Glyph_Atlas :: struct {
    texture: u32,           // Texture ID, on GPU
    pixels: []u8,           // CPU-side copy of the atlas texture
    width: i32,             // Width of the texture in pixels in GPU
    height: i32,            // Height of the texure in pixels in GPU

    /* State for packing the atlas */
    cursor_x: i32,          // Cursor position on X axis where to write the next glyph in the texture
    cursor_y: i32,          // Cursor position on Y axis where to write the next glyph in the texture
    row_h: i32,             // Row height in texture
}

@(private = "file")
State :: struct {
    window: ^sdl.Window,
    gl_ctx: sdl.GLContext,
    proj: matrix[4, 4]f32,             // Converts coordinates into the -1..1 box the GPU actually renders 
    fps: Maybe(u64),

    rect_renderer: Maybe(Renderer),
    texture_renderer: Maybe(Renderer),
    text_renderer: Maybe(Renderer),
}

@(private = "file")
s: ^State


get_window :: proc() -> ^sdl.Window {
    return s.window
}

set_fps :: proc(fps: u64) {
    s.fps = fps
}

update_projection :: proc() -> (w, h: i32) {
    ok := sdl.GetWindowSizeInPixels(s.window, &w, &h)
    if w <= 0 || h <= 0 || !ok {
        assert(false, "Failed to update projection")
        return
    }

    gl.Viewport(0, 0, w, h)
    s.proj = glm.mat4Ortho3d(0, f32(w), f32(h), 0, -1, 1)
    return w, h
}

init :: proc(
    init_flags: sdl.InitFlags,
    title: cstring,
    window_w: i32,
    window_h: i32,
    window_flags: sdl.WindowFlags,
    gl_major: i32 = 3,
    gl_minor: i32 = 3,
) -> (^sdl.Window, bool) {
    s = new(State)

    if !sdl.Init(init_flags) {
        destroy_state()

        fmt.eprintln("Sdl init error -> ", sdl.GetError())
        return nil, false
    }

    sdl.GL_SetAttribute(sdl.GL_CONTEXT_MAJOR_VERSION, gl_major)
    sdl.GL_SetAttribute(sdl.GL_CONTEXT_MINOR_VERSION, gl_minor)
    sdl.GL_SetAttribute(sdl.GL_CONTEXT_PROFILE_MASK, transmute(i32)sdl.GL_CONTEXT_PROFILE_CORE)

    s.window = sdl.CreateWindow(
        title,
        window_w,
        window_h,
        sdl.WINDOW_OPENGL + window_flags
    )

    if s.window == nil {
        destroy_state()
        sdl.Quit()

        fmt.eprintln("Failed to create window -> ", sdl.GetError())
        return nil, false
    }

    s.gl_ctx = sdl.GL_CreateContext(s.window)
    if s.gl_ctx == nil {
        sdl.DestroyWindow(s.window)
        destroy_state()
        sdl.Quit()

        fmt.eprintln("Failed to create OpenGL context -> ", sdl.GetError())
        return nil, false
    }

    gl.load_up_to(int(gl_major), int(gl_minor), sdl.gl_set_proc_address)

    gl.Enable(gl.BLEND)
    gl.BlendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)

    if !load_rect_renderer() {
        fmt.eprintln("Failed to load Rect renderer")

        sdl.DestroyWindow(s.window)
        destroy_state()
        sdl.Quit()
        return nil, false
    }

    if !load_texture_renderer() {
        fmt.eprintln("Failed to load Texture renderer")

        destroy_rect_renderer()
        sdl.DestroyWindow(s.window)
        destroy_state()
        sdl.Quit()
        return nil, false

    }

    if !load_text_renderer() {
        fmt.eprintln("Failed to load Text renderer")

        destroy_rect_renderer()
        destroy_texture_renderer()
        sdl.DestroyWindow(s.window)
        destroy_state()
        sdl.Quit()
        return nil, false
    }

    return s.window, true
}

swap_window :: proc(window: ^sdl.Window, start_ns: sdl.Uint64) {
    sdl.GL_SwapWindow(window)

    if fps, ok := s.fps.?; ok {
        elapsed_ns := sdl.GetTicksNS() - start_ns
        frame_ns := 1e9 / fps

        if elapsed_ns < frame_ns {
            sdl.DelayNS(frame_ns - elapsed_ns)
        }
    }

}

unload :: proc() {
    destroy_rect_renderer()
    destroy_texture_renderer()
    destroy_text_renderer()

    sdl.GL_DestroyContext(s.gl_ctx)
    sdl.DestroyWindow(s.window)

    destroy_state()
    sdl.Quit()
}

@(private = "file")
destroy_state :: proc() {
    free(s)
    s = nil
}

// TODO: testing
font_resize :: proc(font: ^Font, size: f32) -> bool {
    if err := ft.set_pixel_sizes(font.face, 0, u32(size)); err != .Ok {
        fmt.eprintln("Failed to resize font")
        return false
    }

    clear(&font.glyphs)

    // OpenGL 4.4
    //gl.ClearTexImage(font.atlas.texture, 0, gl.RED, gl.UNSIGNED_BYTE, nil)
    gl.BindTexture(gl.TEXTURE_2D, font.atlas.texture)
    gl.TexImage2D(gl.TEXTURE_2D, 0, gl.R8, font.atlas.width, font.atlas.height, 0,gl.RED, gl.UNSIGNED_BYTE, nil)

    font.atlas.cursor_x = 0
    font.atlas.cursor_y = 0
    font.atlas.row_h = 0

    return true
}

load_font :: proc(font_file: cstring, font_size: f32) -> (Font, bool) {
    lib: ft.Library
    if ft.init_free_type(&lib) != ft.Error.Ok {
        fmt.eprintln("Failed to init FreeType")
        return {}, false
    }

    face: ft.Face
    if err := ft.new_face(lib, font_file, 0, &face); err != ft.Error.Ok {
        fmt.eprintln("Failed to create new face")
        ft.done_free_type(lib)
        return {}, false
    }

    // Set font size
    // Derive width from height
    ft.set_pixel_sizes(face, 0, u32(font_size))

    scale := f32(font_size) / f32(face.units_per_em)
    f := Font{
        file_path = font_file,
        lib = lib,
        face = face,

        size = font_size,
        scale = scale,
        ascent = f32(face.ascender) * scale,
        descent = f32(face.descender) * scale,
        line_height = f32(face.height) * scale,

        atlas = {
            width = FONT_ATLAS_WIDTH,
            height = FONT_ATLAS_HEIGHT,
            pixels = make([]u8, FONT_ATLAS_WIDTH*FONT_ATLAS_HEIGHT),
        }
    }

    gl.GenTextures(1, &f.atlas.texture)
    gl.BindTexture(gl.TEXTURE_2D, f.atlas.texture)
    gl.PixelStorei(gl.UNPACK_ALIGNMENT, 1)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
    gl.TexImage2D(gl.TEXTURE_2D, 0, gl.R8, f.atlas.width, f.atlas.height, 0, gl.RED, gl.UNSIGNED_BYTE, raw_data(f.atlas.pixels))

    return f, true
}

unload_font :: proc(font: ^Font) {
    gl.DeleteTextures(1, &font.atlas.texture)
    font.atlas.texture = 0

    ft.done_face(font.face)
    ft.done_free_type(font.lib)

    delete(font.glyphs)

    //free(font) // seg fault
    font^ = {}
}

// Loads glyphs on command
@(private = "file")
get_glyph :: proc(font: ^Font, ch: rune) -> (Glyph, bool) {
    if g, found := font.glyphs[i32(ch)]; found {
        return g, true
    }

    glyph_index := ft.get_char_index(font.face, c.ulong(ch))
    if glyph_index == 0 {
        //fmt.eprintln("Character codepoint is not defined in the font: ", ch)
        return {}, false
    }

    ft.load_glyph(font.face, glyph_index, {.Render, .Force_Autohint})
    bm := font.face.glyph.bitmap
    slot := font.face.glyph

    // space / empty glyph: advance only
    if bm.width == 0 || bm.rows == 0 {
        g := Glyph{ advance = f32(slot.metrics.hori_advance) / 64 }
        font.glyphs[i32(ch)] = g
        return g, true
    }

    // allocate using the ACTUAL rendered size, not the pre-computed box
    cx, cy, ok := atlas_alloc(&font.atlas, i32(bm.width), i32(bm.rows))
    if !ok {
        fmt.eprintln("Could not allocate space in glyph atlas")
        return {}, false
    }

    aw := font.atlas.width
    ix := i32(cx)
    iy := i32(cy)

    // copy tight bitmap into atlas at (cx, cy)
    for y in 0..<int(bm.rows) {
        src := y * int(bm.pitch)
        for x in 0..<int(bm.width) {
            font.atlas.pixels[(iy + i32(y))*aw + (ix + i32(x))] = bm.buffer[src + x]
        }
    }

    // upload sub-region
    gl.BindTexture(gl.TEXTURE_2D, font.atlas.texture)
    gl.PixelStorei(gl.UNPACK_ALIGNMENT, 1)
    gl.PixelStorei(gl.UNPACK_ROW_LENGTH, aw)
    gl.TexSubImage2D(gl.TEXTURE_2D, 0, ix, iy, i32(bm.width), i32(bm.rows), gl.RED, gl.UNSIGNED_BYTE, rawptr(&font.atlas.pixels[iy*aw + ix]))
    gl.PixelStorei(gl.UNPACK_ROW_LENGTH, 0)

    g := Glyph{
        uv = Rect{ x = f32(cx), y = f32(cy), w = f32(bm.width), h = f32(bm.rows) },
        offset = { f32(slot.bitmap_left), -f32(slot.bitmap_top) },
        advance = f32(slot.metrics.hori_advance) / 64,
    }

    font.glyphs[i32(ch)] = g
    return g, true
}
// TODO: grow the atlas if full
@(private = "file")
@(require_results)
atlas_alloc :: proc(a: ^Glyph_Atlas, w, h: i32) -> (x, y: i32, ok: bool) {
    PAD :: 2 // there was some bleeding so add a small pad

    if a.cursor_x + w > a.width {
        a.cursor_x = 0
        a.cursor_y += a.row_h
        a.row_h = 0
    }

    // TODO: atlas full -> grow
    if a.cursor_y + h > a.height {
        assert(false, "Atlas full. No grow implemented. What to do")
        return 0, 0, false
    } 

    x = a.cursor_x
    y = a.cursor_y
    a.cursor_x += w + PAD

    if h > a.row_h {
        a.row_h = h
    }
    return x, y, true
}

print_atlas :: proc(font: Font) {
    stbi.write_png(
        "atlas.png",
        font.atlas.width,
        font.atlas.height,
        1,
        raw_data(font.atlas.pixels),
        c.ptrdiff_t(font.atlas.width))
}

// Returns the width of the text in px
@(require_results)
measure_text :: proc(font: ^Font, text: string) -> f32 {
    width: f32
    for c in text {
        g, ok := get_glyph(font, c)
        if !ok do return 0

        width += g.advance
    }

    return width
}

text_batch_begin :: proc(f: ^Font) {
    clear(&f.text_verts)
}

text_batch_add :: proc(font: ^Font, text: string, pos: Vec2, color: Color, max_width: Maybe(f32) = nil) {
    build_text_vertices(font, text, pos.x, pos.y, &font.text_verts, color, max_width)
}

text_batch_draw :: proc(font: ^Font) {
    if len(font.text_verts) == 0 do return

    // Bind the shader, VAO, font atlas, and VBO as in your current draw_text.
    // Set u_proj and u_tex, but no longer set u_color.
    r, ok := s.text_renderer.?

    assert(ok, "Missing text renderer")
    assert(r.id > 0, "Text renderer shader program is not set")

    u := r.uniforms

    assert(i32(u["u_tex"].kind) != 0, "Missing shader variable 'u_tex'")
    assert(i32(u["u_proj"].kind) != 0, "Missing shader variable 'u_proj'")

    gl.UseProgram(r.id)

    gl.UniformMatrix4fv(u["u_proj"].location, 1, false, &s.proj[0,0])
    gl.Uniform1i(u["u_tex"].location, 0)

    gl.ActiveTexture(gl.TEXTURE0)
    gl.BindVertexArray(r.vao)

    gl.BindTexture(gl.TEXTURE_2D, font.atlas.texture)
    gl.BindBuffer(gl.ARRAY_BUFFER, r.vbo)

    gl.BufferData(gl.ARRAY_BUFFER, len(font.text_verts) * size_of(Vertex), raw_data(font.text_verts), gl.DYNAMIC_DRAW)
    gl.DrawArrays(gl.TRIANGLES, 0, i32(len(font.text_verts)))

    /*gl.BufferData(gl.ARRAY_BUFFER, len(font.text_verts)*size_of(Vertex), raw_data(font.text_verts), gl.DYNAMIC_DRAW)
    gl.DrawArrays(gl.TRIANGLES, 0, i32(len(font.text_verts)))*/
}

draw_text :: proc(text: string, pos: Vec2, color: Color, font: ^Font) {
    text_batch_begin(font)
    text_batch_add(font, text, pos, color)
    text_batch_draw(font)
    /*r, ok := s.text_renderer.?

    assert(ok, "Missing text renderer")
    assert(r.id > 0, "Text renderer shader program is not set")

    u := r.uniforms

    assert(i32(u["u_tex"].kind) != 0, "Missing shader variable 'u_tex'")
    assert(i32(u["u_proj"].kind) != 0, "Missing shader variable 'u_proj'")
    assert(i32(u["u_color"].kind) != 0, "Missing shader variable 'u_color'")

    gl.UseProgram(r.id)

    gl.ActiveTexture(gl.TEXTURE0)
    gl.BindVertexArray(r.vao)

    //build_text_vertices(font, text, pos.x, pos.y, &font.text_verts)

    gl.BindTexture(gl.TEXTURE_2D, font.atlas.texture)
    gl.BindBuffer(gl.ARRAY_BUFFER, r.vbo)
    gl.BufferData(gl.ARRAY_BUFFER, len(font.text_verts)*size_of(Vertex), raw_data(font.text_verts), gl.DYNAMIC_DRAW)

    gl.UniformMatrix4fv(u["u_proj"].location, 1, false, &s.proj[0,0])
    gl.Uniform1i(u["u_tex"].location, 0)
    gl.Uniform4f(u["u_color"].location, f32(color.r)/255, f32(color.g)/255, f32(color.b)/255, f32(color.a))

    gl.DrawArrays(gl.TRIANGLES, 0, i32(len(font.text_verts)))*/
}

@(private = "file")
build_text_vertices :: proc(font: ^Font, text: string, x, y: f32, verts: ^[dynamic]Vertex, color: Color, max_width: Maybe(f32) = nil) {
    //clear(verts)
    //reserve(verts, len(text) * 6)
    reserve(verts, len(verts^) + len(text) * 6)

    rgba := [4]f32{color.r / 255, color.g / 255, color.b / 255, color.a}

    inv_w := 1.0 / f32(font.atlas.width)
    inv_h := 1.0 / f32(font.atlas.height)

    pen_x := x
    baseline := y + font.ascent
    mw, has_max_width := max_width.?

    for r in text {
        if r == '\n' {
            pen_x = x
            baseline += font.line_height
            continue
        }

        g, ok := get_glyph(font, r)
        if !ok do g, _ = get_glyph(font,'?') // fallback

        if g.uv.w <= 0 || g.uv.h <= 0 {
            pen_x += g.advance
            continue
        }

        // Where to draw
        x0 := math.floor(pen_x + g.offset.x + 0.5)
        y0 := math.floor(baseline + g.offset.y + 0.5)
        x1 := x0 + g.uv.w
        y1 := y0 + g.uv.h


        // Where in atlas
        u0 := g.uv.x * inv_w
        v0 := g.uv.y * inv_h
        u1 := (g.uv.x + g.uv.w) * inv_w
        v1 := (g.uv.y + g.uv.h) * inv_h

        append(verts,
            Vertex{{x0, y0}, {u0, v0}, rgba}, // top-left
            Vertex{{x1, y0}, {u1, v0}, rgba}, // top-right
            Vertex{{x1, y1}, {u1, v1}, rgba}, // bottom-right
            Vertex{{x0, y0}, {u0, v0}, rgba}, // top-left
            Vertex{{x1, y1}, {u1, v1}, rgba}, // bottom-right
            Vertex{{x0, y1}, {u0, v1}, rgba}, // bottom-left
        )

        pen_x += g.advance
        if has_max_width && pen_x >= (mw + x) {
            break
        }
    }
}

draw_texture :: proc(texture: Texture, dst: Rect) {
    x, y := dst.x, dst.y
    w, h := dst.w, dst.h

    vertices := [?]f32{
        x,     y,     0, 0,
        x,     y + h, 0, 1,
        x + w, y,     1, 0,
        x + w, y + h, 1, 1,
    }
    
    r, ok := s.texture_renderer.?

    assert(ok, "Texture renderer should not be nil")
    assert(r.id > 0, "Texture renderer shader program is not set")

    assert(i32(r.uniforms["tex"].kind) != 0, "Could not find shader variable 'tex'")
    assert(i32(r.uniforms["proj"].kind) != 0, "Could not find shader variable 'proj'")

    gl.BindBuffer(gl.ARRAY_BUFFER, r.vbo)
    gl.BufferData(gl.ARRAY_BUFFER, size_of(vertices), raw_data(&vertices), gl.DYNAMIC_DRAW)

    gl.UseProgram(r.id)
    gl.Uniform1i(r.uniforms["tex"].location, 0)
    gl.UniformMatrix4fv(r.uniforms["proj"].location, 1, gl.FALSE, &s.proj[0][0])
    gl.ActiveTexture(gl.TEXTURE0)
    gl.BindTexture(gl.TEXTURE_2D, texture.id)
    gl.BindVertexArray(r.vao)
    gl.DrawElements(gl.TRIANGLES, 6, gl.UNSIGNED_INT, nil)
}

// If size is nil the load the image
// with original size otherwise resize
load_texture_from_memory :: proc(buffer: [^]byte, len: i32, size: Maybe([2]i64) = nil) -> (Texture, bool) {
    w, h, ch: i32
    data := stbi.load_from_memory(buffer, len, &w, &h, &ch, 4)
    if data == nil {
        return {}, false
    }
    defer stbi.image_free(data)

    s, resize := size.?
    dst: [^]u8
    if resize {
        dst = make([^]u8, s.x * s.y * 4)
        stbi.resize_uint8_linear(data, i64(w), i64(h), 0, dst, s.x, s.y, 0, stbi.pixel_layout.RGBA)
    }

    tex: u32
    gl.GenTextures(1, &tex)
    gl.BindTexture(gl.TEXTURE_2D, tex)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)

    if resize {
        gl.TexImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, i32(s.x), i32(s.y), 0, gl.RGBA, gl.UNSIGNED_BYTE, dst)
    } else {
        gl.TexImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, data)
    }
    gl.BindTexture(gl.TEXTURE_2D, 0)

    if resize {
        free(dst)
    }

    t := Texture{
        id = tex,
        width = resize ? f32(s.x) : f32(w),
        height = resize ? f32(s.y) : f32(h)
    }

    return t, true
}

load_texture :: proc(path: string, size: Maybe([2]i64) = nil) -> (Texture, bool) {
    cpath := strings.clone_to_cstring(path)
    defer delete(cpath)

    w, h, ch: i32
    data := stbi.load(cpath, &w, &h, &ch, 4)
    if data == nil {
        return {}, false
    }
    defer stbi.image_free(data)

    s, resize := size.?
    dst: [^]u8
    if resize {
        dst = make([^]u8, s.x * s.y * 4)
        stbi.resize_uint8_linear(data, i64(w), i64(h), 0, dst, s.x, s.y, 0, stbi.pixel_layout.RGBA)
    }
    
    tex: u32
    gl.GenTextures(1, &tex)
    gl.BindTexture(gl.TEXTURE_2D, tex)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)

    if resize {
        gl.TexImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, i32(s.x), i32(s.y), 0, gl.RGBA, gl.UNSIGNED_BYTE, dst)
    } else {
        gl.TexImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, data)
    }
    gl.BindTexture(gl.TEXTURE_2D, 0)

    if resize {
        free(dst)
    }

    // unbind
    gl.BindTexture(gl.TEXTURE_2D, 0)

    t := Texture{
        id = tex,
        width = resize ? f32(s.x) : f32(w),
        height = resize ? f32(s.y) : f32(h)
    }

    return t, true
}

destroy_texture :: proc(t: ^Texture) {
    gl.DeleteTextures(1, &t.id)
    t^ = {}
}

@(private = "file")
load_texture_renderer :: proc() -> bool {
    program_id := gl.load_shaders_source(TEXTURE_VERTEX_SOURCE, TEXTURE_FRAGMENT_SOURCE) or_return

    r := Renderer{
        id = program_id
    }

    gl.GenVertexArrays(1, &r.vao)
    gl.GenBuffers(1, &r.vbo)
    gl.GenBuffers(1, &r.ebo)

    gl.BindVertexArray(r.vao)
    gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, r.ebo)

    indices := [?]u32{
        0, 1, 2,
        2, 1, 3
    }

    gl.BufferData(gl.ELEMENT_ARRAY_BUFFER, size_of(indices), raw_data(&indices), gl.STATIC_DRAW)

    stride := i32(4 * size_of(f32))
    gl.BindBuffer(gl.ARRAY_BUFFER, r.vbo)
    gl.EnableVertexAttribArray(0)
    gl.VertexAttribPointer(0, 2, gl.FLOAT, gl.FALSE, stride, 0)
    gl.EnableVertexAttribArray(1)
    gl.VertexAttribPointer(1, 2, gl.FLOAT, gl.FALSE, stride, uintptr(2 * size_of(f32)))

    // unbind
    gl.BindVertexArray(0)
    gl.BindBuffer(gl.ARRAY_BUFFER, 0)
    gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, 0)

    r.uniforms = gl.get_uniforms_from_program(r.id)
    s.texture_renderer = r
    return true
}

@(private = "file")
destroy_texture_renderer :: proc() {
    renderer, ok := s.texture_renderer.?
    if !ok {
        assert(ok, "Where is the texture renderer?")
        return
    }

    gl.destroy_uniforms(renderer.uniforms)
    gl.DeleteVertexArrays(1, &renderer.vao)
    gl.DeleteBuffers(1, &renderer.vbo)
    gl.DeleteBuffers(1, &renderer.ebo)
	gl.DeleteProgram(renderer.id)
}

@(private = "file")
load_text_renderer :: proc() -> bool {
    program_id := gl.load_shaders_source(TEXT_VERTEX_SOURCE, TEXT_FRAGMENT_SOURCE) or_return

    r := Renderer{
        id = program_id
    }

    gl.GenVertexArrays(1, &r.vao)
    gl.BindVertexArray(r.vao)
    gl.GenBuffers(1, &r.vbo)
    gl.BindBuffer(gl.ARRAY_BUFFER, r.vbo)

    stride := i32(size_of(Vertex))
    gl.EnableVertexAttribArray(2)
    gl.VertexAttribPointer(2, 4, gl.FLOAT, gl.FALSE, stride, offset_of(Vertex, color))

    gl.EnableVertexAttribArray(0)
    gl.VertexAttribPointer(0, 2, gl.FLOAT, gl.FALSE, stride, 0)
    gl.EnableVertexAttribArray(1)
    gl.VertexAttribPointer(1, 2, gl.FLOAT, gl.FALSE, stride, offset_of(Vertex, uv))
    gl.BindVertexArray(0) // unbind to avoid accidental mutation

    r.uniforms = gl.get_uniforms_from_program(r.id)
    s.text_renderer = r

    return true
}

@(private = "file")
destroy_text_renderer :: proc() {
    r, ok := s.text_renderer.?
    if !ok do return

    gl.DeleteVertexArrays(1, &r.vao)
    gl.DeleteBuffers(1, &r.vbo)
    gl.DeleteProgram(r.id)
}

@(private = "file")
load_rect_renderer :: proc() -> bool {
    program_id := gl.load_shaders_source(RECT_VERTEX_SOURCE, RECT_FRAGMENT_SOURCE) or_return

    r := Renderer{
        id = program_id
    }

    // Rectangle
    vertices := [?]f32{
        -0.5,  0.5, 0.0,
         0.5, -0.5, 0.0,
         0.5,  0.5, 0.0,
        -0.5, -0.5, 0.0,
         0.5, -0.5, 0.0,
        -0.5,  0.5, 0.0,
    }

    gl.GenVertexArrays(1, &r.vao)
    gl.BindVertexArray(r.vao)

    gl.GenBuffers(1, &r.vbo)
    gl.BindBuffer(gl.ARRAY_BUFFER, r.vbo)
    gl.BufferData(gl.ARRAY_BUFFER, size_of(vertices), raw_data(&vertices), gl.STATIC_DRAW)
    gl.EnableVertexAttribArray(0)
    gl.VertexAttribPointer(0, 3, gl.FLOAT, gl.FALSE, 3 * size_of(f32), 0)

    // unbind
    gl.BindVertexArray(0)
    gl.BindBuffer(gl.ARRAY_BUFFER, 0)
    gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, 0)

    r.uniforms = gl.get_uniforms_from_program(r.id)
    s.rect_renderer = r

    return true
}

@(private = "file")
destroy_rect_renderer :: proc() {
    renderer, ok := s.rect_renderer.?
    if !ok do return

    gl.destroy_uniforms(renderer.uniforms)
    gl.DeleteVertexArrays(1, &renderer.vao)
    gl.DeleteBuffers(1, &renderer.vbo)
	gl.DeleteProgram(renderer.id)
}


draw_rect_ex :: proc(r: Rect, color: Color, radius: Vec4 = {0,0,0,0}) {
    renderer, ok := s.rect_renderer.?

    assert(ok, "Rect renderer should not be nil")
    assert(renderer.id > 0, "Rect renderer shader program is not set")

    assert(i32(renderer.uniforms["u_mvp"].kind) != 0, "Missing shader variable 'u_mvp'")
    assert(i32(renderer.uniforms["u_color"].kind) != 0, "Missing shader variable 'u_color'")
    assert(i32(renderer.uniforms["u_size"].kind) != 0, "Missing shader variable 'u_size'")
    assert(i32(renderer.uniforms["u_radius"].kind) != 0, "Missing shader variable 'u_radius'")

    gl.UseProgram(renderer.id)
    gl.BindVertexArray(renderer.vao)

    // @note(ksala): position rect by the top left corner
    model := glm.mat4Translate({r.x + r.w/2, r.y + r.h/2, 0}) * glm.mat4Scale({r.w, r.h, 1})
    mvp := s.proj * model

    uniforms := renderer.uniforms

    gl.UniformMatrix4fv(uniforms["u_mvp"].location, 1, false, &mvp[0,0])
    gl.Uniform4f(uniforms["u_color"].location, f32(color.r)/255, f32(color.g)/255, f32(color.b)/255, f32(color.a))
    gl.Uniform2f(uniforms["u_size"].location, r.w, r.h)
    gl.Uniform4f(uniforms["u_radius"].location, radius[2], radius[3], radius[0], radius[1])
    gl.DrawArrays(gl.TRIANGLES, 0, 6)
}

create_text :: proc(font: ^Font, label: string) -> Text {
    width := measure_text(font, label)

    txt := Text{
        font = font,
        value = label,
        width = width,
        height = font.line_height
    }

    return txt
}

