/*
    TODO:
    - Draw a rounded corner rectangle
    - Render image
    - Draw text
 */
package sdl_gl

import sdl "vendor:sdl3"
import gl "vendor:OpenGL"
import glm "core:math/linalg/glsl"

import "core:fmt"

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

STEEL_BLUE :: Color{32, 128, 200, 255}
BLACK :: Color{0, 0, 0, 255}

WINDOW_WIDTH :: 1000
WINDOW_HEIGHT :: 500

GL_MAJOR :: 3
GL_MINOR :: 3

Program :: enum {
    Solid, // for rects and lines
    Texture, // for images
    Text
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
    programs: map[Program]u32,
    gl_uniform: GL_Uniform,

    // Map entered coordinates into clip space -1..1
    // To use friendlier coordinates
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

        /*draw_rect_ex({10, 100, 100, 100}, STEEL_BLUE, {20, 20, 0,0})
        draw_rect_ex({500, 100, 500, 50}, STEEL_BLUE)*/

        draw_rect_ex({f32(w/2) - 250 - 2.5, f32(h/2) - 500 - 2.5, 500 + 5, 1000 + 5}, BLACK, {20, 20, 20, 20})
        draw_rect_ex({f32(w/2) - 250, f32(h/2) - 500, 500, 1000}, STEEL_BLUE, {15, 15, 15, 15})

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

