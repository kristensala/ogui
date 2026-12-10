package sdl_gl

// @note(ksala): use for rendering rectangles
vertex_source := ```
    #version 330 core
    layout(location = 0) in vec3 a_pos;
    uniform mat4 u_mvp;
    out vec2 v_local;
    void main() {
        v_local = a_pos.xy;
        gl_Position = u_mvp * vec4(a_pos, 1.0);
    }
```

fragment_source := ```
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
```

///////////////// TEXT

// @note(ksala): use for rendering text and images
text_vertex_source := ```
    #version 330 core
    layout(location = 0) in vec2 a_pos;  // pixels, top-left origin
    layout(location = 1) in vec2 a_uv;   // normalized [0,1] atlas UV

    uniform mat4 u_proj;                 // orthographic: pixels -> NDC

    out vec2 v_uv;

    void main() {
        v_uv = a_uv;
        gl_Position = u_proj * vec4(a_pos, 0.0, 1.0);
    }
```

text_fragment_source := ```
    #version 330 core
    in vec2 v_uv;
    uniform sampler2D u_tex;
    uniform vec4 u_color;
    out vec4 frag_color;
    void main() {
        float coverage = texture(u_tex, v_uv).r;
        frag_color = vec4(u_color.rgb, u_color.a * coverage);
    }
```

////////////////// IMAGE

image_vertex_src := ```
    #version 330 core
    layout (location = 0) in vec2 aPos;
    layout (location = 1) in vec2 aUV;

    out vec2 UV;
    uniform mat4 proj;

    void main() {
        gl_Position = proj * vec4(aPos, 0.0, 1.0);
        UV = aUV;
    }
```

image_fragment_shader_source := ```
    #version 330 core
    in vec2 UV;
    out vec4 FragColor;
    uniform sampler2D tex;

    void main() {
        FragColor = texture(tex, UV);
    }
```

