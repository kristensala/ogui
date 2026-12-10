// rounded corner rectangle example AI generated example with some changes by me
package ogl

import "vendor:glfw"
import gl "vendor:OpenGL"

VERTEX_SOURCE : cstring = `
#version 330 core
layout(location=0) in vec2 a_pos;
out vec2 v_uv;
void main() {
    v_uv = a_pos * 0.5 + 0.5;
    gl_Position = vec4(a_pos, 0.0, 1.0);
}
`

FRAGMENT_SOURCE : cstring = `
#version 330 core
uniform vec2  u_size;
uniform vec4  u_color;
uniform float u_radius;
in vec2 v_uv;
out vec4 FragColor;
float sdRoundBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
void main() {
    vec2 p = (v_uv - 0.5) * u_size;
    vec2 b = u_size * 0.5;
    float d = sdRoundBox(p, b, u_radius);
    float aa = fwidth(d);
    float alpha = 1.0 - smoothstep(-aa, aa, d);
    FragColor = vec4(u_color.rgb, u_color.a * alpha);
}
`

quad := [?]f32{
    -1, -1,  1, -1,  1,  1,
    -1, -1,  1,  1, -1,  1,
}

set_source :: proc(shader: u32, source: ^cstring) {
    gl.ShaderSource(shader, 1, source, nil)
}

compile :: proc(type_: u32, source: ^cstring) -> u32 {
    shader := gl.CreateShader(type_)
    set_source(shader, source)
    gl.CompileShader(shader)
    return shader
}

main :: proc() {
    if !glfw.Init() {
        return
    }
    defer glfw.Terminate()

    glfw.WindowHint(glfw.CONTEXT_VERSION_MAJOR, 3)
    glfw.WindowHint(glfw.CONTEXT_VERSION_MINOR, 3)
    glfw.WindowHint(glfw.OPENGL_PROFILE, glfw.OPENGL_CORE_PROFILE)

    window := glfw.CreateWindow(800, 600, "rounded rect", nil, nil)
    if window == nil {
        return
    }

    glfw.MakeContextCurrent(window)
    gl.load_up_to(3, 3, glfw.gl_set_proc_address)

    program := gl.CreateProgram()
    vs := compile(u32(gl.VERTEX_SHADER), &VERTEX_SOURCE)
    fs := compile(gl.FRAGMENT_SHADER, &FRAGMENT_SOURCE)
    defer {
        gl.DeleteShader(vs)
        gl.DeleteShader(fs)
    }

    gl.AttachShader(program, vs)
    gl.AttachShader(program, fs)
    gl.LinkProgram(program)
    gl.UseProgram(program)

    vao: u32
    vbo: u32
    gl.GenVertexArrays(1, &vao)
    gl.GenBuffers(1, &vbo)
    gl.BindVertexArray(vao)
    gl.BindBuffer(gl.ARRAY_BUFFER, vbo)
    gl.BufferData(gl.ARRAY_BUFFER, size_of(quad), &quad[0], gl.STATIC_DRAW)
    gl.VertexAttribPointer(0, 2, gl.FLOAT, gl.FALSE, 0, 0)
    gl.EnableVertexAttribArray(0)

    gl.Enable(gl.BLEND)
    gl.BlendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)

    u_size   := gl.GetUniformLocation(program, "u_size")
    u_color  := gl.GetUniformLocation(program, "u_color")
    u_radius := gl.GetUniformLocation(program, "u_radius")

    for !glfw.WindowShouldClose(window) {
        fbw, fbh := glfw.GetFramebufferSize(window)
        gl.ClearColor(0.1, 0.1, 0.1, 1.0)
        gl.Clear(gl.COLOR_BUFFER_BIT)

        draw_rect({100, fbh-200}, {200, 100}, u_size, u_color, u_radius)
        draw_rect({500, fbh-200}, {100, 100}, u_size, u_color, u_radius)

        glfw.SwapBuffers(window)
        glfw.PollEvents()
    }
}

draw_rect :: proc(pos: [2]i32, size: [2]i32, u_size, u_color, u_radius: i32) {
    gl.Viewport(pos.x, pos.y, size.x, size.y)
    gl.Uniform2f(u_size, f32(size.x), f32(size.y))
    gl.Uniform4f(u_color, 0.2, 0.6, 1.0, 1.0)
    gl.Uniform1f(u_radius, 10) // corner radius
    gl.DrawArrays(gl.TRIANGLES, 0, 6)
}
