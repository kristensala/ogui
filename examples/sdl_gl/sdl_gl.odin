/*
    TODO:
    - Draw a rectangle
    - Draw a rounded corner rectangle
    - Ability to position and set a size and the color for the shapes
    - Draw a circle
    - Render image
 */
package sdl_gl

import sdl "vendor:sdl3"
import gl "vendor:OpenGL"
import glm "core:math/linalg/glsl"

import "core:fmt"

Vec2 :: [2]f32

Rect :: struct {
    x, y, w, h: f32
}

Color :: struct {
    r: i32,
    g: i32,
    b: i32,
    a: i32
}

STEEL_BLUE :: Color{32, 128, 200, 255}

WINDOW_WIDTH :: 1000
WINDOW_HEIGHT :: 500

GL_MAJOR :: 3
GL_MINOR :: 3


Program :: enum {
    Solid, // for rects and lines
    Texture, // for images
    Text
}

State :: struct {
    window: ^sdl.Window,

    gl_context: sdl.GLContext,
    programs: map[Program]u32,
    gl_uniforms: map[string]gl.Uniform_Info,

    // Map window coordinates into clip space (-1..1)
    projection: matrix[4, 4]f32
}

@(private = "file")
s: ^State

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

    // TODO: not supported. Why?
    ok = sdl.SetWindowSurfaceVSync(s.window, 1)
    if !ok {
        fmt.eprintf("Failed: SetWindowSurfaceVSync -> %s", sdl.GetError())
    }

    gl.load_up_to(GL_MAJOR, GL_MINOR, sdl.gl_set_proc_address)

    // For smooth edges
    gl.Enable(gl.BLEND)
    gl.BlendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)

    w, h: i32
    sdl.GetWindowSizeInPixels(s.window, &w, &h)
    gl.Viewport(0, 0, w, h)

    program, program_ok := gl.load_shaders_source(vertex_shader_source, fragment_shader_source)
	if !program_ok {
		fmt.eprintln("Failed to create GLSL program")
		return
	}
    s.programs[.Solid] = program

	defer gl.DeleteProgram(s.programs[.Solid])
	gl.UseProgram(s.programs[.Solid])

    // Example: uniforms["u_color"].location insted of color_loc := gl.GetUniformLocation(program, "u_color")
    s.gl_uniforms = gl.get_uniforms_from_program(s.programs[.Solid])
	defer delete(s.gl_uniforms)

    vertices := [?]f32{
        // Trangle 0-2
        -0.5, -0.5, 0.0,
        0.5, -0.5, 0.0,
        0, 0.5, 0.0,

        // Rectangle/quad 3-8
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

    running := true
    main_loop: for running {
        event: sdl.Event
        for sdl.PollEvent(&event) {
            #partial switch event.type {
            case .QUIT:
                running = false
                break
            case .WINDOW_RESIZED:
                on_window_resized()
                break
            }
        }

        {
            w, h: i32
            ok := sdl.GetWindowSizeInPixels(s.window, &w, &h)
            gl.Viewport(0, 0, w, h)
            s.projection = glm.mat4Ortho3d(0, f32(w), f32(h), 0, -1, 1)
        }

        gl.ClearColor(0.2, 0.3, 0.3, 1.0)
        gl.Clear(gl.COLOR_BUFFER_BIT)

        draw_rect_ex({0, 100, 100, 100}, STEEL_BLUE)
        draw_rect_ex({500, 100, 100, 100}, STEEL_BLUE)

        sdl.GL_SwapWindow(s.window)
    }

}

@(private = "file")
on_window_resized :: proc() {
    w, h: i32
    ok := sdl.GetWindowSizeInPixels(s.window, &w, &h)
    if ok {
        gl.Viewport(0, 0, w, h)
    }
}

draw_rect_ex :: proc(r: Rect, color: Color) {
    model := glm.mat4Translate({r.x + r.w/2, r.y + r.h/2, 0}) * glm.mat4Scale({r.w, r.h, 1})
    mvp := s.projection * model

    color_loc := s.gl_uniforms["u_color"].location
    mvp_loc := s.gl_uniforms["u_mvp"].location

    gl.UniformMatrix4fv(mvp_loc, 1, false, &mvp[0,0])
    gl.Uniform4f(color_loc, f32(color.r)/255, f32(color.g)/255, f32(color.b)/255, f32(color.a)/255)
    gl.DrawArrays(gl.TRIANGLES, 3, 6)
}

destroy :: proc() {
    free(s)
}

vertex_shader_source: string = `
#version 330 core
layout (location = 0) in vec3 aPos;
uniform mat4 u_mvp;
void main() {
    gl_Position = u_mvp * vec4(aPos, 1.0);
}
`

fragment_shader_source : string = `
#version 330 core
uniform vec4 u_color;
out vec4 FragColor;
void main() {
    FragColor = u_color;
}
`
