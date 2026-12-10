package ogui

import sdl "vendor:sdl3"
import gl "vendor:OpenGL"
import stbi "vendor:stb/image"
import glm "core:math/linalg/glsl"

import "core:fmt"

Vec4 :: [4]f32

BLACK :: Color{0,0,0,255}

Color :: struct {
    r: f32,
    g: f32,
    b: f32,
    a: f32,
}

Rect :: struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
}

Renderer :: struct {
    id: u32,                        // Shader program id
    vao: u32,                       // Vertex Array Object
    vbo: u32,                       // Vertex Buffer Object
    ebo: u32,
    uniforms: gl.Uniforms
}

Texture :: struct {
    id: u32,        // OpenGL texture id
    width: f32,
    height: f32
}

State :: struct {
    window: ^sdl.Window,
    gl_ctx: sdl.GLContext,
    proj: matrix[4, 4]f32,

    rect_renderer: Maybe(Renderer),
    texture_renderer: Maybe(Renderer),
}

@(private = "file")
s: ^State

get_window :: proc() -> ^sdl.Window {
    return s.window
}

update_projection :: proc() {
    w, h: i32
    ok := sdl.GetWindowSizeInPixels(s.window, &w, &h)
    if w <= 0 || h <= 0 || !ok do return

    gl.Viewport(0, 0, w, h)
    s.proj = glm.mat4Ortho3d(0, f32(w), f32(h), 0, -1, 1)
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
        destroy_state()
        sdl.DestroyWindow(s.window)
        sdl.Quit()

        fmt.eprintln("Failed to create OpenGL context -> ", sdl.GetError())
        return nil, false
    }

    gl.load_up_to(int(gl_major), int(gl_minor), sdl.gl_set_proc_address)

    gl.Enable(gl.BLEND)
    gl.BlendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)

    w, h: i32
    sdl.GetWindowSizeInPixels(s.window, &w, &h)
    gl.Viewport(0, 0, w, h)
    s.proj = glm.mat4Ortho3d(0, f32(w), f32(h), 0, -1, 1)

    return s.window, true
}

unload :: proc() {
    destroy_state()

    sdl.GL_DestroyContext(s.gl_ctx)
    sdl.DestroyWindow(s.window)
    sdl.Quit()

}

destroy_state :: proc() {
    s^ = {}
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
    if !ok do return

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

load_texture_from_memory :: proc(buffer: [^]byte, len: i32) -> (Texture, bool) {
    x, y, ch: i32
    data := stbi.load_from_memory(buffer, len, &x, &y, &ch, 4)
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
    gl.TexImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, x, y, 0, gl.RGBA, gl.UNSIGNED_BYTE, data)
    gl.BindTexture(gl.TEXTURE_2D, 0)

    t := Texture{
        id = tex,
        width = f32(x),
        height = f32(y)
    }

    return t, true
}

load_texture_from_image :: proc(path: cstring) -> (Texture, bool) {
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
    gl.TexImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, data)
    gl.BindTexture(gl.TEXTURE_2D, 0)

    t := Texture{
        id = tex,
        width = f32(w),
        height = f32(h)
    }

    return t, true
}

destroy_texture :: proc(t: ^Texture) {
    gl.DeleteTextures(1, &t.id)
    t^ = {}
}

load_texture_renderer :: proc() -> bool {
    program_id, ok := gl.load_shaders_source(texture_vertex_source, texture_fragment_source)
    if !ok {
        fmt.eprintln("Failed to load texture renderer")
        return false
    }

    r := Renderer{
        id = program_id
    }

    // Unbind buffers before - good practice
    gl.BindBuffer(gl.ARRAY_BUFFER, 0)
    gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, 0)
    gl.BindVertexArray(0)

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
    gl.VertexAttribPointer(1, 2, gl.FLOAT, gl.FALSE, stride, 2 * size_of(f32))
    gl.BindVertexArray(0) // unbind

    r.uniforms = gl.get_uniforms_from_program(r.id)
    s.texture_renderer = r
    return true
}

destroy_texture_renderer :: proc() {
    renderer, ok := s.texture_renderer.?
    if !ok do return

    gl.destroy_uniforms(renderer.uniforms)
    gl.DeleteVertexArrays(1, &renderer.vao)
    gl.DeleteBuffers(1, &renderer.vbo)
    gl.DeleteBuffers(1, &renderer.ebo)
	gl.DeleteProgram(renderer.id)
}

load_rect_renderer :: proc() -> bool {
    program_id, ok := gl.load_shaders_source(rect_vertex_source, rect_fragment_source)
    if !ok {
        fmt.eprintln("Failed to load rect renderer")
        return false
    }

    r := Renderer{
        id = program_id
    }

    // Rectangle
    vertices := [?]f32{
        -0.5, 0.5, 0.0,
        0.5, -0.5, 0.0,
        0.5, 0.5, 0.0,
        -0.5, -0.5, 0.0,
        0.5, -0.5, 0.0,
        -0.5, 0.5, 0.0,
    }

    gl.GenVertexArrays(1, &r.vao)
    gl.BindVertexArray(r.vao)

    gl.GenBuffers(1, &r.vbo)
    gl.BindBuffer(gl.ARRAY_BUFFER, r.vbo)
    gl.BufferData(gl.ARRAY_BUFFER, size_of(vertices), raw_data(&vertices), gl.STATIC_DRAW)
    gl.EnableVertexAttribArray(0)
    gl.VertexAttribPointer(0, 3, gl.FLOAT, gl.FALSE, 3 * size_of(f32), 0)
    gl.BindVertexArray(0) // unbind to avoid accidental mutation

    r.uniforms = gl.get_uniforms_from_program(r.id)
    s.rect_renderer = r

    return true
}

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
    if !ok do return

    gl.UseProgram(renderer.id)
    gl.BindVertexArray(renderer.vao)

    // @note(ksala): position rect by the top left corner
    model := glm.mat4Translate({r.x + r.w/2, r.y + r.h/2, 0}) * glm.mat4Scale({r.w, r.h, 1})
    mvp := s.proj * model

    uniforms := renderer.uniforms

    gl.UniformMatrix4fv(uniforms["u_mvp"].location, 1, false, &mvp[0,0])
    gl.Uniform4f(uniforms["u_color"].location, f32(color.r)/255, f32(color.g)/255, f32(color.b)/255, f32(color.a)/255)
    gl.Uniform2f(uniforms["u_size"].location, r.w, r.h)
    gl.Uniform4f(uniforms["u_radius"].location, radius[2], radius[3], radius[0], radius[1])
    gl.DrawArrays(gl.TRIANGLES, 0, 6)
}

