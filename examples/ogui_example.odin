package ogui_example

import og "../"
import sdl "vendor:sdl3"
import gl "vendor:OpenGL"

App_State :: struct {
    running: bool
}

s: ^App_State

main :: proc() {
    _, ok := og.init({.VIDEO},
            "OGUI",
            1000,
            500,
            {.RESIZABLE})

    ensure(ok)
    defer og.unload()

    s = new(App_State)

    sdl.GL_SetSwapInterval(1)

    og.load_rect_renderer()
    defer og.destroy_rect_renderer()

    og.load_texture_renderer()
    defer og.destroy_texture_renderer()

    t, _ := og.load_texture_from_image("./assets/avatar.png")
    defer og.destroy_texture(&t)

    s.running = true
    main_loop: for s.running {
        event: sdl.Event
        for sdl.PollEvent(&event) {
            #partial switch event.type {
            case .QUIT:
                s.running = false
                break
            case .WINDOW_PIXEL_SIZE_CHANGED:
                og.update_projection()
            }
        }

        gl.ClearColor(0.2, 0.3, 0.3, 1.0)
        gl.Clear(gl.COLOR_BUFFER_BIT)

        render()

        og.draw_texture(t, {200, 200, 50, 75})

        sdl.GL_SwapWindow(og.get_window())
    }
}

render :: proc() {
    og.draw_rect_ex({10, 10, 100, 100}, og.BLACK, {20, 0, 0, 0})
}


