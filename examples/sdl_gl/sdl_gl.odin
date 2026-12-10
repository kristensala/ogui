/*
    TODO:
    - Might have to migrate over to Freetype for text rendering. Stbtt small font is blurry and there is no hinting
    - Text font seems too small for the given font size
    - Render image

    # Text rendering::
    https://dev.to/shreyaspranav/how-to-render-truetype-fonts-in-opengl-using-stbtruetypeh-1p5k

    # To read
    https://antongerdelan.net/opengl/vertexbuffers.html
    https://open.gl/textures
    https://learnopengl.com/In-Practice/Text-Rendering
    https://en.wikibooks.org/wiki/OpenGL_Programming/Modern_OpenGL_Tutorial_Text_Rendering_01
    https://www.monotype.com/resources/monotype-labs/gpu-text-rendering-techniques


    # Hand made hero (font starting from day 162)
    https://www.youtube.com/watch?v=ZK7PezR1KgU
    https://www.youtube.com/watch?v=jG9qVQ450GA

    https://lazyfoo.net/tutorials/OpenGL/index.php

 */
package sdl_gl

import "core:c"

import sdl "vendor:sdl3"
import gl "vendor:OpenGL"
import glm "core:math/linalg/glsl"

import stbtt "vendor:stb/truetype"
import stbi "vendor:stb/image"

import "core:fmt"
import "core:os"

Vec2 :: [2]f32
Vec4 :: [4]f32

Size :: struct {
    w, h: f32
}

Rect :: struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
}

Texture :: struct {
    id: u32,
    width: f32,
    height: f32
}

Color :: struct {
    r: f32,
    g: f32,
    b: f32,
    a: f32,
}

Vertex :: struct {
    pixels: [2]f32,
    uv: [2]f32
}

Glyph :: struct {
    uv: Rect,       // Position in glyph atlas texture
    offset: Vec2,   // Offset from baseline to left/top of glyph; bearingX/Y
    advance: f32,   // Offset to advance to the next glyph on X axis
}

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

Font :: struct {
    data: []u8,                     // Font data from font file
    info: stbtt.fontinfo,
    size: f32,                      // Font size
    scale: f32,                     // Scale for pixel height. Used for calculating pixel values
    ascent: f32,                    // Distance above the baseline to the top of the tallest glyph in px
    descent: f32,                   // Distance below the baseline to the bottom of the glyph; Value is usually negative in px
    line_gap: f32,                  // Extra space before next line in px
    line_height: f32,               // Ascent - descent + line gap

    atlas: Glyph_Atlas,
    glyphs: map[i32]Glyph,           // Stored glyphs in atlas; Key is the codepoint
}

// Colors
STEEL_BLUE :: Color{32, 128, 200, 255}
BLACK :: Color{0, 0, 0, 255}
WHITE :: Color{255, 255, 255, 255}

WINDOW_WIDTH :: 1000
WINDOW_HEIGHT :: 500

GL_MAJOR :: 3
GL_MINOR :: 3

ATLAS_W :: 1024
ATLAS_H :: 1024

// Program -> Shader
Program_Type :: enum {
    Solid, // for rects and lines
    Text, // for text and font atlas
    Texture,
}

Solid_Uniform :: struct {
    color_loc: i32,
    mvp_loc: i32,
    radius_loc: i32,
    size_loc: i32
}

Text_Uniform :: struct {
    proj_loc: i32,
    tex_loc: i32,
    color_loc: i32,
}

Texture_Uniform :: struct {
    proj_loc: i32,
    tex_loc: i32,
    color_loc: i32,
}

Uniform :: union {
    Solid_Uniform,
    Text_Uniform,
    Texture_Uniform
}

Program :: struct {
    id: u32,
    type: Program_Type,
    vao, vbo, ebo: u32,
    uniform: Uniform
}

State :: struct {
    window: ^sdl.Window,

    gl_context: sdl.GLContext,
    programs: [Program_Type]Program,

    // Map entered coordinates into clip space -1..1
    // to use friendlier coordinates
    projection: matrix[4, 4]f32,

    text_verts: [dynamic]Vertex,
}

@(private = "file")
s: ^State

// TODO: load font using freetype
load_font_ft :: proc() {
}

@(require_results)
load_font :: proc(path: string, size: f32) -> (Font, bool) {
    font := Font{}

    font_data, err := os.read_entire_file_from_path(path, context.allocator)
    if err != nil {
        return {}, false
    }
    font.data = font_data

    if !stbtt.InitFont(&font.info, raw_data(font.data), 0) {
        return {}, false
    }

    font.size = size
    //font.scale = stbtt.ScaleForPixelHeight(&font.info, f32(size))
    font.scale = stbtt.ScaleForMappingEmToPixels(&font.info, f32(size))


    // Unscaled font design units, not pixels.
    // For pixels multiply values with the scale value
    // Ex: ascent_px = font.ascent * font.scale
    ascent, descent, line_gap: i32
    stbtt.GetFontVMetrics(&font.info, &ascent, &descent, &line_gap)

    // Store values as px
    font.ascent = f32(ascent) * font.scale
    font.descent = f32(descent) * font.scale
    font.line_gap = f32(line_gap) * font.scale

    // font.ascent - font.descent because font.descent is usually negative
    font.line_height = font.ascent - font.descent + font.line_gap

    font.atlas.width = ATLAS_W
    font.atlas.height = ATLAS_H

    font.atlas.pixels = make([]u8, font.atlas.width * font.atlas.height)

    gl.GenTextures(1, &font.atlas.texture)
    gl.BindTexture(gl.TEXTURE_2D, font.atlas.texture)
    gl.PixelStorei(gl.UNPACK_ALIGNMENT, 1)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
    gl.TexImage2D(gl.TEXTURE_2D, 0, gl.R8, font.atlas.width, font.atlas.height, 0, gl.RED, gl.UNSIGNED_BYTE, raw_data(font.atlas.pixels))
    return font, true
}

destroy_font :: proc(font: ^Font) {
    gl.DeleteTextures(1, &font.atlas.texture)
    delete(font.data)
    delete(font.glyphs)
}

get_glyph :: proc(font: ^Font, ch: rune) -> (Glyph, bool) {
    g, found := font.glyphs[i32(ch)]
    if found {
        return g, true
    }

    glyph_index := stbtt.FindGlyphIndex(&font.info, ch)
    if glyph_index == 0 {
        fmt.eprintln("Character codepoint is not defined in the font")
        return {}, false
    }

    // Get the bounding box of glyph's rasterized pixels.
    // Used for atlas packing to not waste any space.
    // x0 = leftmost inked pixel
    // x1 = rightmost inked pixel
    // y0 = topmost inked pixel
    // y1 = bottommost inked pixel
    x0, y0, x1, y1: i32
    stbtt.GetGlyphBitmapBox(&font.info, glyph_index, font.scale, font.scale, &x0, &y0, &x1, &y1)

    bitmap_box_width := x1 - x0
    bitmap_box_height := y1 - y0

    // Space or a char which does not have any ink,
    // but still has an advance so we need a glyph
    if bitmap_box_width == 0 || bitmap_box_height == 0 {
        advance: i32
        stbtt.GetGlyphHMetrics(&font.info, glyph_index, &advance, nil)
        g = { 
            advance = f32(advance) * font.scale
        }

        font.glyphs[i32(ch)] = g
        return g, true
    }

    // Coords where to write the new glyph
    cursor_x, cursor_y, ok := atlas_alloc(&font.atlas, bitmap_box_width, bitmap_box_height)
    if !ok {
        fmt.eprintln("Could not allocate space in glyph atlas")
        return {}, false
    }

    dst := &font.atlas.pixels[cursor_y * font.atlas.width + cursor_x]
    stbtt.MakeGlyphBitmap(
        &font.info,
        dst,
        bitmap_box_width,
        bitmap_box_height,
        font.atlas.width,
        font.scale,
        font.scale,
        glyph_index)

    // Upload the new glyph bitmap; Update texture
    gl.BindTexture(gl.TEXTURE_2D, font.atlas.texture)
    gl.PixelStorei(gl.UNPACK_ALIGNMENT, 1) // rows are 1-byte-aligned
    gl.PixelStorei(gl.UNPACK_ROW_LENGTH, font.atlas.width) // source row stride
    gl.TexSubImage2D(gl.TEXTURE_2D, 0, cursor_x, cursor_y, bitmap_box_width, bitmap_box_height, gl.RED, gl.UNSIGNED_BYTE, dst)
    gl.PixelStorei(gl.UNPACK_ROW_LENGTH, 0) // reset for other uploads

    // TODO: lsb is not used, why?
    adv, lsb: i32
    stbtt.GetGlyphHMetrics(&font.info, glyph_index, &adv, &lsb)

    g = {
        uv = Rect{x = f32(cursor_x), y = f32(cursor_y), w = f32(bitmap_box_width), h = f32(bitmap_box_height)},
        offset = {f32(x0), f32(y0)},
        advance = f32(adv) * font.scale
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

// Grow the size of the glyph atlas
@(private = "file")
atlas_grow :: proc(a: ^Glyph_Atlas) {
    // TODO
}


@(private = "file")
build_text_vertices :: proc(font: ^Font, text: string, x, y: f32, verts: ^[dynamic]Vertex) {
    clear(verts)
    reserve(verts, len(text) * 6)

    inv_w := 1.0 / f32(font.atlas.width)
    inv_h := 1.0 / f32(font.atlas.height)

    pen_x := x
    baseline := y + font.ascent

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
        x0 := pen_x + g.offset.x
        y0 := baseline - (g.uv.y - g.offset.y)
        x1 := x0 + g.uv.w
        y1 := y0 + g.uv.h

        // Where in atlas
        u0 := g.uv.x * inv_w
        v0 := g.uv.y * inv_h
        u1 := (g.uv.x + g.uv.w) * inv_w
        v1 := (g.uv.y + g.uv.h) * inv_h

        append(verts,
            Vertex{{x0, y0}, {u0, v0}}, // top-left
            Vertex{{x1, y0}, {u1, v0}}, // top-right
            Vertex{{x1, y1}, {u1, v1}}, // bottom-right
            Vertex{{x0, y0}, {u0, v0}}, // top-left
            Vertex{{x1, y1}, {u1, v1}}, // bottom-right
            Vertex{{x0, y1}, {u0, v1}}, // bottom-left
        )

        pen_x += g.advance
    }
}

measure_text :: proc(font: Font, text: string) -> f32 {
    // TODO
    return 0
}

// Visualize the generated atlas
print_atlas :: proc(font: Font) {
    stbi.write_png(
        "atlas.png",
        font.atlas.width,
        font.atlas.height,
        1,
        raw_data(font.atlas.pixels),
        c.ptrdiff_t(font.atlas.width))
}

main :: proc() {
    s = new(State)
    defer destroy()

    if !sdl.Init({.VIDEO}) {
        return
    }
    defer sdl.Quit()

    sdl.GL_SetAttribute(sdl.GL_CONTEXT_MAJOR_VERSION, GL_MAJOR)
    sdl.GL_SetAttribute(sdl.GL_CONTEXT_MINOR_VERSION, GL_MINOR)
    sdl.GL_SetAttribute(sdl.GL_CONTEXT_PROFILE_MASK, transmute(i32)sdl.GL_CONTEXT_PROFILE_CORE)

    s.window = sdl.CreateWindow(
        "OpenGL",
        WINDOW_WIDTH,
        WINDOW_HEIGHT,
        {.OPENGL, .RESIZABLE})

    ensure(s.window != nil)
    defer sdl.DestroyWindow(s.window)

    s.gl_context = sdl.GL_CreateContext(s.window)
    ensure(s.gl_context != nil)
    defer sdl.GL_DestroyContext(s.gl_context)

    // TODO: read what this does
    ok := sdl.GL_MakeCurrent(s.window, s.gl_context)
    ensure(ok)

    // 1 = vsync on
    is_vsync_on := sdl.GL_SetSwapInterval(1)
    if !is_vsync_on {
        fmt.printfln("Failed to turn on VSync: ", sdl.GetError())
    }

    gl.load_up_to(GL_MAJOR, GL_MINOR, sdl.gl_set_proc_address)

    // For transparency
    gl.Enable(gl.BLEND)
    gl.BlendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)

    w, h: i32
    sdl.GetWindowSizeInPixels(s.window, &w, &h)
    gl.Viewport(0, 0, w, h)

    register_shapes_renderer()
    register_text_renderer()
    register_image_renderer()

    img, _ := load_image("../assets/avatar.png", {10, 10})

    //IBMPlexMono-Regular.ttf
    font, font_ok := load_font("../assets/roboto.ttf", 25)
    if !font_ok {
        fmt.eprintln("Could not load the font")
        return
    }
    defer destroy_font(&font)

    running := true
    main_loop: for running {
        event: sdl.Event
        for sdl.PollEvent(&event) {
            #partial switch event.type {
            case .QUIT:
                running = false
                break
            }
        }
        
        w, h: i32
        ok := sdl.GetWindowSizeInPixels(s.window, &w, &h)
        gl.Viewport(0, 0, w, h)
        s.projection = glm.mat4Ortho3d(0, f32(w), f32(h), 0, -1, 1)

        gl.ClearColor(0.2, 0.3, 0.3, 1.0)
        gl.Clear(gl.COLOR_BUFFER_BIT)

        draw_image(img, {100, 100, img.width, img.height})

        draw_rect_ex(
            {f32(w/2) - 250 - 2.5, f32(h/2) - 500 - 2.5, 500 + 5, 1000 + 5}, 
            STEEL_BLUE, 
            {20, 20, 20, 20})

        x := f32(w/2) - 250
        y := f32(h/2) - 500
        enable_scissor_mode(i32(x), i32(y), 500, 1000)
        draw_rect_ex(
            {x, y, 500, 1000},
            BLACK,
            {17, 17, 17, 17})

        draw_text("testia 112üÜÜÕ90=0ää341234123fasasdfoi;lajsdf", {x + 10 , y + 10}, WHITE, &font)
        end_scissor_mode()

        draw_text("This is another line", {10,50}, BLACK, &font)


        sdl.GL_SwapWindow(s.window)
    }

}

enable_scissor_mode :: proc(x, y, w, h: i32) {
    gl.Enable(gl.SCISSOR_TEST)
    gl.Scissor(x, y, w, h)
}

end_scissor_mode :: proc() {
    gl.Disable(gl.SCISSOR_TEST)
} 

register_text_renderer :: proc() {
    text_program, ok := gl.load_shaders_source(text_vertex_source, text_fragment_source)
    if !ok {
        fmt.eprintln("Failed to create GLSL program")
        return
    }

    s.programs[.Text] = {
        id = text_program,
        uniform = Text_Uniform{}
    }

    p := &s.programs[.Text]
    gl.GenVertexArrays(1, &p.vao)
    gl.BindVertexArray(p.vao)
    gl.GenBuffers(1, &p.vbo)
    gl.BindBuffer(gl.ARRAY_BUFFER, p.vbo)

    stride := i32(size_of(Vertex))
    gl.EnableVertexAttribArray(0)
    gl.VertexAttribPointer(0, 2, gl.FLOAT, gl.FALSE, stride, 0)
    gl.EnableVertexAttribArray(1)
    gl.VertexAttribPointer(1, 2, gl.FLOAT, gl.FALSE, stride, offset_of(Vertex, uv))
    gl.BindVertexArray(0) // unbind to avoid accidental mutation

    u := &s.programs[.Text].uniform.(Text_Uniform)

    u.proj_loc = gl.GetUniformLocation(text_program, "u_proj")
    u.tex_loc = gl.GetUniformLocation(text_program, "u_tex")
    u.color_loc = gl.GetUniformLocation(text_program, "u_color")
}

destroy_text_renderer :: proc() {
    gl.DeleteVertexArrays(1, &s.programs[.Text].vao)
    gl.DeleteBuffers(1, &s.programs[.Text].vbo)
    gl.DeleteProgram(s.programs[.Text].id)
}


// @todo: is size is present resize the image
load_image :: proc(path: cstring, size: Maybe(Size)) -> (Texture, bool) {
    w, h, ch: i32
    data := stbi.load(path, &w, &h, &ch, 4)
    if data == nil {
        return {}, false
    }
    defer stbi.image_free(data)

    tex: u32
    gl.GenTextures(1, &tex)
    gl.BindTexture(gl.TEXTURE_2D, tex)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
    gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
    gl.TexImage2D(gl.TEXTURE_2D, 0, gl.RGBA, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, data)

    return Texture{id = tex, width = f32(w), height = f32(h)}, true
}

draw_image :: proc(texture: Texture, dst: Rect) {
    x, y := dst.x, dst.y
    w, h := dst.w, dst.h

    vertices := [?]f32{
        x,     y,     0, 0,
        x,     y + h, 0, 1,
        x + w, y,     1, 0,
        x + w, y + h, 1, 1,
    }
    
    r := s.programs[.Texture]

    gl.BindBuffer(gl.ARRAY_BUFFER, r.vbo)
    gl.BufferData(gl.ARRAY_BUFFER, size_of(vertices), raw_data(&vertices), gl.DYNAMIC_DRAW)

    gl.UseProgram(r.id)
    gl.Uniform1i(gl.GetUniformLocation(r.id, "tex"), 0)
    gl.UniformMatrix4fv(gl.GetUniformLocation(r.id, "proj"), 1, gl.FALSE, &s.projection[0][0])
    gl.ActiveTexture(gl.TEXTURE0)
    gl.BindTexture(gl.TEXTURE_2D, texture.id)
    gl.BindVertexArray(r.vao)
    gl.DrawElements(gl.TRIANGLES, 6, gl.UNSIGNED_INT, nil)
}

register_image_renderer :: proc() -> bool {
    program, program_ok := gl.load_shaders_source(image_vertex_src, image_fragment_shader_source)
    if !program_ok {
        fmt.eprintln("Failed to create GLSL program")
        return false
    }

    s.programs[.Texture] = {
        id = program,
        type = .Texture,
        uniform = Texture_Uniform{}
    }

    p := &s.programs[.Texture]

    gl.GenVertexArrays(1, &p.vao)
    gl.GenBuffers(1, &p.vbo)
    gl.GenBuffers(1, &p.ebo)

    gl.BindVertexArray(p.vao)
    gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, p.ebo)

    indices := [?]u32{
        0, 1, 2,
        2, 1, 3
    }
    gl.BufferData(gl.ELEMENT_ARRAY_BUFFER, size_of(indices), raw_data(&indices), gl.STATIC_DRAW)

    stride := i32(4 * size_of(f32))
    gl.BindBuffer(gl.ARRAY_BUFFER, p.vbo)
    gl.EnableVertexAttribArray(0)
    gl.VertexAttribPointer(0, 2, gl.FLOAT, gl.FALSE, stride, 0)
    gl.EnableVertexAttribArray(1)
    gl.VertexAttribPointer(1, 2, gl.FLOAT, gl.FALSE, stride, 2 * size_of(f32))
    gl.BindVertexArray(0) // unbind to avoid accidental mutation

    return true
}

destroy_image_renderer :: proc() {
    gl.DeleteVertexArrays(1, &s.programs[.Texture].vao)
    gl.DeleteBuffers(1, &s.programs[.Texture].vbo)
    gl.DeleteProgram(s.programs[.Texture].id)
}

register_shapes_renderer :: proc() {
    program, program_ok := gl.load_shaders_source(vertex_source, fragment_source)
    if !program_ok {
        fmt.eprintln("Failed to create GLSL program")
        return
    }
    s.programs[.Solid] = {
        id = program,
        uniform = Solid_Uniform{}
    }

    u := &s.programs[.Solid].uniform.(Solid_Uniform)

    u.color_loc = gl.GetUniformLocation(s.programs[.Solid].id, "u_color")
    u.mvp_loc = gl.GetUniformLocation(s.programs[.Solid].id, "u_mvp")
    u.radius_loc = gl.GetUniformLocation(s.programs[.Solid].id, "u_radius")
    u.size_loc = gl.GetUniformLocation(s.programs[.Solid].id, "u_size")

    // Rectangle
    vertices := [?]f32{
        -0.5, 0.5, 0.0,
        0.5, -0.5, 0.0,
        0.5, 0.5, 0.0,
        -0.5, -0.5, 0.0,
        0.5, -0.5, 0.0,
        -0.5, 0.5, 0.0,
    }

    gl.GenVertexArrays(1, &s.programs[.Solid].vao)
    gl.BindVertexArray(s.programs[.Solid].vao)

    gl.GenBuffers(1, &s.programs[.Solid].vbo)
    gl.BindBuffer(gl.ARRAY_BUFFER, s.programs[.Solid].vbo)
    gl.BufferData(gl.ARRAY_BUFFER, size_of(vertices), raw_data(&vertices), gl.STATIC_DRAW)
    gl.EnableVertexAttribArray(0)
    gl.VertexAttribPointer(0, 3, gl.FLOAT, gl.FALSE, 3 * size_of(f32), 0)
    gl.BindVertexArray(0) // unbind to avoid accidental mutation
}

destroy_shapes_renderer :: proc() {
    gl.DeleteVertexArrays(1, &s.programs[.Solid].vao)
    gl.DeleteBuffers(1, &s.programs[.Solid].vbo)
	gl.DeleteProgram(s.programs[.Solid].id)
}

draw_text :: proc(text: string, pos: Vec2, color: Color, font: ^Font) {
    p := &s.programs[.Text] 
    gl.UseProgram(p.id)

    gl.ActiveTexture(gl.TEXTURE0)
    gl.BindVertexArray(p.vao)

    build_text_vertices(font, text, pos.x, pos.y, &s.text_verts)

    gl.BindTexture(gl.TEXTURE_2D, font.atlas.texture)
    gl.BindBuffer(gl.ARRAY_BUFFER, p.vbo)
    gl.BufferData(gl.ARRAY_BUFFER, len(s.text_verts)*size_of(Vertex), raw_data(s.text_verts), gl.DYNAMIC_DRAW)

    u := p.uniform.(Text_Uniform)

    gl.UniformMatrix4fv(u.proj_loc, 1, false, &s.projection[0,0])
    gl.Uniform1i(u.tex_loc, 0)
    gl.Uniform4f(u.color_loc, f32(color.r)/255, f32(color.g)/255, f32(color.b)/255, f32(color.a)/255)

    gl.DrawArrays(gl.TRIANGLES, 0, i32(len(s.text_verts)))
}

draw_rect_ex :: proc(r: Rect, color: Color, radius: Vec4 = {0,0,0,0}) {
    gl.UseProgram(s.programs[.Solid].id)
    gl.BindVertexArray(s.programs[.Solid].vao)

    // @note(ksala): position rect by the top left corner
    model := glm.mat4Translate({r.x + r.w/2, r.y + r.h/2, 0}) * glm.mat4Scale({r.w, r.h, 1})
    mvp := s.projection * model

    uniform := s.programs[.Solid].uniform.(Solid_Uniform)

    gl.UniformMatrix4fv(uniform.mvp_loc, 1, false, &mvp[0,0])
    gl.Uniform4f(uniform.color_loc, f32(color.r)/255, f32(color.g)/255, f32(color.b)/255, f32(color.a)/255)
    gl.Uniform2f(uniform.size_loc, r.w, r.h)
    gl.Uniform4f(uniform.radius_loc, radius[2], radius[3], radius[0], radius[1])
    gl.DrawArrays(gl.TRIANGLES, 0, 6)
}

destroy :: proc() {
    destroy_shapes_renderer()
    destroy_text_renderer()
    destroy_image_renderer()
    delete(s.text_verts)

    s^ = {}
}

