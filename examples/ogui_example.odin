package ogui_example

import og "../"
import sdl "vendor:sdl3"
import gl "vendor:OpenGL"
import fmt "core:fmt"

// https://lazyfoo.net/articles/article06/index.php
State :: struct {
    handle_event: proc "c" (v: rawptr, e: sdl.Event),
    update: proc(v: rawptr),
    render: proc(v: rawptr),
}

Main_View :: struct {
    using state: State

}

Settings_View :: struct {
    using state: State

}

Command_Palette :: struct {
    using state: State,

    input: string,
    search_results: [dynamic]string,

    bounds: og.Rect
}

View :: union {
    ^Main_View,
    ^Settings_View,
    ^Command_Palette
}

App_State :: struct {
    running: bool,

    current_view: View,
    main_view: Main_View,
    settings_view: Settings_View,
    command_palette: Command_Palette
}

s: ^App_State

command_palette :: Command_Palette{
    bounds = og.Rect{500, 500, 500, 1000},
    update = proc(v: rawptr) {
        data := (^Command_Palette)(v)
    },
    render = proc(v: rawptr) {
        data := (^Command_Palette)(v)

        og.draw_rect_ex(data.bounds, og.BROWN, {20,20,20,20})
    },
}

main :: proc() {
    window, ok := og.init({.VIDEO},
        "OGUI",
        1000,
        500,
        {.RESIZABLE})

    ensure(ok)
    defer og.unload()

    s = new(App_State)
    s.command_palette = command_palette

    s.current_view = &s.command_palette

    // vsync enabled
    sdl.GL_SetSwapInterval(1)

    t, _ := og.load_texture("./assets/avatar.png")
    defer og.destroy_texture(&t)

    t1, _ := og.load_texture("./assets/img1.jpg")
    defer og.destroy_texture(&t1)

    f, font_loaded := og.load_font("./assets/JetBrainsMono-Regular.ttf", 18)
    if !font_loaded {
        return
    }
    defer og.unload_font(&f)

    f1, _ := og.load_font("./assets/JetBrainsMono-Regular.ttf", 50)
    if !font_loaded {
        return
    }
    defer og.unload_font(&f1)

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

        og.draw_rect_ex({10, 10, 100, 100}, og.BLACK, {20, 0, 0, 0})

        og.draw_texture(t, {10, 200, 50, 75})
        og.draw_texture(t1, {10, 300, 200, 200})

        og.draw_text("Hellope: OGUI font size 18", {10, 500}, og.WHITE, &f)
        og.draw_text("Line 2: font size 50", {10, 520}, og.WHITE, &f1)
        og.draw_text("Line 3 ööööäüõÜÕ: font size 50 abcdefghijklmnopqrstuv[](){}<>;:'!@#$%^&*--+)_~", {10, 580}, og.WHITE, &f)

        #partial switch v in s.current_view {
            case ^Command_Palette:
                v.render(v)
        }

        sdl.GL_SwapWindow(window)
    }
    //og.print_atlas(f1)
}

