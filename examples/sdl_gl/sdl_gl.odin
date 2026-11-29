package sdl_gl

import sdl "vendor:sdl3"
import gl "vendor:OpenGL"
import "core:math/linalg/glsl"

import "core:fmt"

Vec2 :: [2]f32

WINDOW_WIDTH :: 1000
WINDOW_HEIGHT :: 500

GL_MAJOR :: 3
GL_MINOR :: 3

vertex_shader_source: string = `
#version 330 core
layout (location = 0) in vec3 aPos;
uniform mat4 u_mvp;
void main() {
    gl_Position = vec4(aPos, 1.0);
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

State :: struct {
    window: ^sdl.Window,
    gl_context: sdl.GLContext
}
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
    gl.Viewport(0, 0, WINDOW_WIDTH, WINDOW_HEIGHT)

    program, program_ok := gl.load_shaders_source(vertex_shader_source, fragment_shader_source)
	if !program_ok {
		fmt.eprintln("Failed to create GLSL program")
		return
	}
	defer gl.DeleteProgram(program)
	gl.UseProgram(program)

    // Example: uniforms[u_color]
    /*uniforms := gl.get_uniforms_from_program(program)
	defer delete(uniforms)*/

    // Triangle
    vertices := [?]f32{
        -0.5, -0.5, 0.0,
        0.5, -0.5, 0.0,
        0, 0.5, 0.0,
    }

    // TODO: read what all this here does
    // Vertext Array Object (VAO)
    vao: u32
    gl.GenVertexArrays(1, &vao); defer gl.DeleteVertexArrays(1, &vao)
    gl.BindVertexArray(vao)

    // initialization of OpenGL buffers
    // Vertext Buffer Object
    vbo: u32
    gl.GenBuffers(1, &vbo); defer gl.DeleteBuffers(1, &vbo)
    gl.BindBuffer(gl.ARRAY_BUFFER, vbo)

    gl.BufferData(gl.ARRAY_BUFFER, size_of(vertices), raw_data(&vertices), gl.STATIC_DRAW)
    gl.VertexAttribPointer(0, 3, gl.FLOAT, gl.FALSE, 3 * size_of(f32), 0)
    gl.EnableVertexAttribArray(0)

    //projection := glsl.mat4Ortho3d(0, f32(WINDOW_WIDTH), f32(WINDOW_HEIGHT), 0, -1, 1)
    color_loc := gl.GetUniformLocation(program, "u_color")
    mvp_loc := gl.GetUniformLocation(program, "u_mvp")

    running := true
    main_loop: for running {
        event: sdl.Event
        for sdl.PollEvent(&event) {
            #partial switch event.type {
            case .QUIT:
                running = false
                break
            case .WINDOW_RESIZED:
                w, h: i32
                ok := sdl.GetWindowSize(s.window, &w, &h)
                if ok {
                    gl.Viewport(0,0,w,h)
                }
                break
            }
        }

        gl.ClearColor(0.2, 0.3, 0.3, 1.0)
        gl.Clear(gl.COLOR_BUFFER_BIT)

        gl.Uniform4f(color_loc, 1.0, 0.0, 0.0, 1.0)
        gl.DrawArrays(gl.TRIANGLES, 0, 3)


        sdl.GL_SwapWindow(s.window)
    }

}

destroy :: proc() {
    free(s)
}

