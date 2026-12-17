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

    // vsync enabled
    sdl.GL_SetSwapInterval(1)

    og.load_rect_renderer()
    defer og.destroy_rect_renderer()

    og.load_texture_renderer()
    defer og.destroy_texture_renderer()

    og.load_text_renderer()
    defer og.destroy_text_renderer()

    t, _ := og.load_texture("./assets/avatar.png")
    defer og.destroy_texture(&t)

    t1, _ := og.load_texture("./assets/img1.jpg")
    defer og.destroy_texture(&t1)

//JetBrainsMono-Regular.ttf
    f, font_loaded := og.load_font("./assets/JetBrainsMono-Regular.ttf", 15)
    if !font_loaded {
        return
    }
    defer og.unload_font(&f)

    f1, _ := og.load_font("./assets/JetBrainsMono-Regular.ttf", 50)
    if !font_loaded {
        return
    }
    defer og.unload_font(&f1)

    g, _ := og.get_glyph(&f, 'R')
    g1, _ := og.get_glyph(&f, 's')
    g2, _ := og.get_glyph(&f, 'R')

    //og.print_atlas(f)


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

        og.draw_texture(t, {10, 200, 50, 75})
        og.draw_texture(t1, {10, 300, 200, 200})

        og.draw_text("Hellope: OGUI font size 15", {10, 500}, og.WHITE, &f)
        og.draw_text("Line 2: font size 50", {10, 520}, og.WHITE, &f1)

        sdl.GL_SwapWindow(og.get_window())
    }
}

render :: proc() {
    og.draw_rect_ex({10, 10, 100, 100}, og.BLACK, {20, 0, 0, 0})
}


