/*
    TODO:
    - Draw a rounded corner rectangle
    - Render image
    - Draw text

    # Text rendering::
    https://dev.to/shreyaspranav/how-to-render-truetype-fonts-in-opengl-using-stbtruetypeh-1p5k

    # To read
    https://antongerdelan.net/opengl/vertexbuffers.html
    https://open.gl/textures
    https://learnopengl.com/In-Practice/Text-Rendering
    https://en.wikibooks.org/wiki/OpenGL_Programming/Modern_OpenGL_Tutorial_Text_Rendering_01
    https://www.monotype.com/resources/monotype-labs/gpu-text-rendering-techniques


    # Hand made hero
    https://www.youtube.com/watch?v=ZK7PezR1KgU
    https://www.youtube.com/watch?v=jG9qVQ450GA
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

Rect :: struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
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
    texture: u32,           // Texture ID
    pixels: []u8,           // CPU-side copy of the atlas texture
    width: i32,             // Width of the texture in pixels in GPU
    height: i32,            // Height of the texure in pixels in GPU

    /* State for the atlas packer */
    cursor_x: i32,          // Cursor position on X axis where to write the next glyph in the texture
    cursor_y: i32,          // Cursor position on Y axis where to write the next glyph in the texture
    row_h: i32,             // Row height in texture
}

Font :: struct {
    data: []u8,                     // Font data from font file
    info: stbtt.fontinfo,
    size: f32,                      // Font size
    scale: f32,                     // Calculated through specified font size
    ascent: i32,                    // Distance above the baseline to the top of the tallest glyph
    descent: i32,                   // Distance below the baseline to the bottom of the glyph; Value is usually negative
    line_gap: i32,                  // Extra space before next line
    line_height: i32,               // Ascent - descent + line gap

    atlas: Glyph_Atlas,
    glyphs: map[i32]Glyph,           // Stored glyphs in atlas; Key is the codepoint
}

STEEL_BLUE :: Color{32, 128, 200, 255}
BLACK :: Color{0, 0, 0, 255}

WINDOW_WIDTH :: 1000
WINDOW_HEIGHT :: 500

GL_MAJOR :: 3
GL_MINOR :: 3

ATLAS_W :: 1024
ATLAS_H :: 1024


Program_Type :: enum {
    Solid, // for rects and lines
    Texture, // for images
}

GL_Uniform :: struct {
    color_loc: i32,
    mvp_loc: i32,
    radius_loc: i32,
    size_loc: i32
}

State :: struct {
    window: ^sdl.Window,

    gl_context: sdl.GLContext,
    programs: map[Program_Type]u32,
    gl_uniform: GL_Uniform,

    // Map entered coordinates into clip space -1..1
    // To use friendlier coordinates
    projection: matrix[4, 4]f32,

    font: Font,
}

@(private = "file")
s: ^State

// @todo: look at raylib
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
    font.scale = stbtt.ScaleForPixelHeight(&font.info, f32(size))

    // Unscaled font design units, not pixels.
    // For pixels multiply values with the scale value
    // Ex: ascent_px = font.ascent * font.scale
    stbtt.GetFontVMetrics(&font.info, &font.ascent, &font.descent, &font.line_gap)

    // font.ascent - font.descent because font.descent is usually negative
    font.line_height = font.ascent - font.descent + font.line_gap

    font.atlas.width = 512
    font.atlas.height = 512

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
        g = { advance = f32(advance) * font.scale }
        font.glyphs[i32(ch)] = g
        return g, true
    }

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

    // Upload the new glyph bitmap
    gl.BindTexture(gl.TEXTURE_2D, font.atlas.texture)
    gl.TexSubImage2D(gl.TEXTURE_2D, 0, cursor_x, cursor_y, bitmap_box_width, bitmap_box_width, gl.RED, gl.UNSIGNED_BYTE, dst)

    adv, lsb: i32
    stbtt.GetGlyphHMetrics(&font.info, glyph_index, &adv, &lsb)

    g = {
        uv = Rect{x = f32(cursor_x), y = f32(cursor_y), w = f32(bitmap_box_width), h = f32(bitmap_box_height)},
        offset = {f32(x0), f32(y0)},
        advance = f32(adv) * font.scale,
    }
    font.glyphs[i32(ch)] = g
    return g, true
}

@(private = "file")
atlas_alloc :: proc(a: ^Glyph_Atlas, w, h: i32) -> (x, y: i32, ok: bool) {
    if a.cursor_x + w > a.width { a.cursor_x = 0; a.cursor_y += a.row_h; a.row_h = 0 }
    if a.cursor_y + h > a.height { return 0, 0, false } // atlas full → grow or flush
    x = a.cursor_x; y = a.cursor_y
    a.cursor_x += w
    if h > a.row_h { a.row_h = h }
    return x, y, true
}


// See the generated atlas
print_atlas :: proc(font: Font) {
    stbi.write_png("atlas.png", font.atlas.width, font.atlas.height, 1, raw_data(font.atlas.pixels), c.ptrdiff_t(font.atlas.width))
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

    // For smooth edges
    gl.Enable(gl.BLEND)
    gl.BlendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)

    w, h: i32
    sdl.GetWindowSizeInPixels(s.window, &w, &h)
    gl.Viewport(0, 0, w, h)

    program, program_ok := gl.load_shaders_source(vertex_source, fragment_source)
	if !program_ok {
		fmt.eprintln("Failed to create GLSL program")
		return
	}
    s.programs[.Solid] = program

	defer gl.DeleteProgram(s.programs[.Solid])
	gl.UseProgram(s.programs[.Solid])

    s.gl_uniform.color_loc = gl.GetUniformLocation(s.programs[.Solid], "u_color")
    s.gl_uniform.mvp_loc = gl.GetUniformLocation(s.programs[.Solid], "u_mvp")
    s.gl_uniform.radius_loc = gl.GetUniformLocation(s.programs[.Solid], "u_radius")
    s.gl_uniform.size_loc = gl.GetUniformLocation(s.programs[.Solid], "u_size")

    // Rectangle
    vertices := [?]f32{
        -0.5, 0.5, 0.0,
        0.5, -0.5, 0.0,
        0.5, 0.5, 0.0,
        -0.5, -0.5, 0.0,
        0.5, -0.5, 0.0,
        -0.5, 0.5, 0.0,
    }

    // TODO: read what all this here does
    // Vertext Array Object (VAO)
    vao: u32
    gl.GenVertexArrays(1, &vao); defer gl.DeleteVertexArrays(1, &vao)
    gl.BindVertexArray(vao)

    // ::initialization of OpenGL buffers::

    // Vertext Buffer Object (VBO)
    vbo: u32
    gl.GenBuffers(1, &vbo); defer gl.DeleteBuffers(1, &vbo)
    gl.BindBuffer(gl.ARRAY_BUFFER, vbo)

    gl.BufferData(gl.ARRAY_BUFFER, size_of(vertices), raw_data(&vertices), gl.STATIC_DRAW)
    gl.VertexAttribPointer(0, 3, gl.FLOAT, gl.FALSE, 3 * size_of(f32), 0)
    gl.EnableVertexAttribArray(0)

    // register texture program
    texture_program, texture_program_ok := gl.load_shaders_source(texture_vertex_source, texture_fragment_source)
    if !program_ok {
        fmt.eprintln("Failed to create GLSL program")
        return
    }
    s.programs[.Texture] = program

    defer gl.DeleteProgram(s.programs[.Texture])
    gl.UseProgram(s.programs[.Texture])

    proj_loc  := gl.GetUniformLocation(texture_program, "u_proj")
    tex_loc   := gl.GetUniformLocation(texture_program, "u_tex")
    color_loc := gl.GetUniformLocation(texture_program, "u_color")

    font, _ := load_font("../assets/IBMPlexMono-Regular.ttf", 20)
    defer destroy_font(&font)

    foo := "ü" 
    for c in foo {
        get_glyph(&font, c)
    }

    print_atlas(font)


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

        draw_rect_ex(
            {f32(w/2) - 250 - 2.5, f32(h/2) - 500 - 2.5, 500 + 5, 1000 + 5}, 
            STEEL_BLUE, 
            {20, 20, 20, 20})

        draw_rect_ex(
            {f32(w/2) - 250, f32(h/2) - 500, 500, 1000},
            BLACK,
            {17, 17, 17, 17})

        sdl.GL_SwapWindow(s.window)
    }

}

draw_rect_ex :: proc(r: Rect, color: Color, radius: Vec4 = {0,0,0,0}) {
    gl.UseProgram(s.programs[.Solid])

    // @note(ksala): position rect by the top left corner
    model := glm.mat4Translate({r.x + r.w/2, r.y + r.h/2, 0}) * glm.mat4Scale({r.w, -r.h, 1})
    mvp := s.projection * model

    gl.UniformMatrix4fv(s.gl_uniform.mvp_loc, 1, false, &mvp[0,0])
    gl.Uniform4f(s.gl_uniform.color_loc, f32(color.r)/255, f32(color.g)/255, f32(color.b)/255, f32(color.a)/255)
    gl.Uniform2f(s.gl_uniform.size_loc, r.w, r.h)
    gl.Uniform4f(s.gl_uniform.radius_loc, radius[0], radius[1], radius[2], radius[3])
    gl.DrawArrays(gl.TRIANGLES, 0, 6)
}

destroy :: proc() {
    free(s)
}

// @note(ksala): use for rendering rectangles
vertex_source := `
#version 330 core
layout(location = 0) in vec3 a_pos;
uniform mat4 u_mvp;
out vec2 v_local;
void main() {
    v_local = a_pos.xy;
    gl_Position = u_mvp * vec4(a_pos, 1.0);
}
`

fragment_source := `
#version 330 core
in vec2 v_local;
uniform vec4 u_color;
uniform vec2 u_size;
uniform vec4 u_radius;
out vec4 frag_color;

float sd_round_box(vec2 p, vec2 b, vec4 r) {
    float c = p.x < 0.0
        ? (p.y < 0.0 ? r.z : r.x)
        : (p.y < 0.0 ? r.w : r.y);
    c = min(c, min(b.x, b.y));
    vec2 q = abs(p) - b + c;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - c;
}

void main() {
    vec2 p = v_local * u_size;
    float d = sd_round_box(p, u_size * 0.5, u_radius);
    float aa = fwidth(d);
    float alpha = 1.0 - smoothstep(-aa, aa, d);
    if (alpha <= 0.0) discard;
    frag_color = vec4(u_color.rgb, u_color.a * alpha);
}
`

// @note(ksala): use for rendering text and images
texture_vertex_source := `
#version 330 core
layout(location = 0) in vec2 a_pos;  // pixels, top-left origin
layout(location = 1) in vec2 a_uv;   // normalized [0,1] atlas UV

uniform mat4 u_proj;                 // orthographic: pixels -> NDC

out vec2 v_uv;

void main() {
    v_uv = a_uv;
    gl_Position = u_proj * vec4(a_pos, 0.0, 1.0);
}
`
texture_fragment_source := `
#version 330 core
in vec2 v_uv;
uniform sampler2D u_tex;
uniform vec4 u_color;
out vec4 frag_color;
void main() {
    float coverage = texture(u_tex, v_uv).r;   // glyph alpha in red channel
    frag_color = vec4(u_color.rgb, u_color.a * coverage);
}
`
