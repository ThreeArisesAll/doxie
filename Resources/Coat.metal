#include <metal_stdlib>
using namespace metal;

struct Vertex {
    float4 p;
    float4 n;
    float4 w;
    uint4 ids;
};

struct Scene {
    float4x4 projection;
    float4x4 spin;
    float4 view;
    float4 pass;
    float4 accent;
    float4 accentStyle;
    float4 tile;
    float4 sprite;
    float4 motion;
    float4 canvas;
};

struct Fragment {
    float4 clip [[position]];
    float3 normal;
    uint material [[flat]];
};

struct Ramp {
    float4 low;
    float4 base;
    float4 high;
    float4 edge;
};

vertex Fragment shapeVertex(uint id [[vertex_id]],device const Vertex *mesh [[buffer(0)]],constant float4x4 *skeleton [[buffer(1)]],constant Scene &scene [[buffer(2)]]) {
    Vertex v = mesh[id];
    float4x4 pose = skeleton[v.ids.x]*v.w.x + skeleton[v.ids.y]*v.w.y + skeleton[v.ids.z]*v.w.z + skeleton[v.ids.w]*v.w.w;
    Fragment f;
    f.clip = scene.projection * pose * float4(v.p.xyz,1);
    f.normal = (scene.spin * pose * float4(v.n.xyz,0)).xyz;
    f.material = uint(v.p.w);
    return f;
}

fragment half4 coat(Fragment f [[stage_in]], constant Ramp *materials [[buffer(0)]],constant Scene &s [[buffer(1)]]) {
    if (s.pass.w > 1.5) return half4(0.09h,0.16h,0.25h,1);
    if (s.pass.w > 0.5) return half4(0.80h,0.86h,0.88h,1);
    float3 n = normalize(f.normal);
    float3 l = normalize(float3(-0.34,-0.48,0.92));
    float sun = dot(n,l);
    float view = max(0.0,dot(n,s.view.xyz));
    Ramp ramp = materials[f.material];
    float transition = clamp(fwidth(sun)*0.55,0.015,0.105);
    float shade = smoothstep(-0.18-transition,-0.18+transition,sun);
    float lit = smoothstep(0.61-transition,0.61+transition,sun);
    float3 rgb = mix(ramp.low.rgb,ramp.base.rgb,shade);
    rgb = mix(rgb,ramp.high.rgb,lit*0.80);
    float ridge = smoothstep(0.57,0.87,n.z) * (1.0-smoothstep(0.21,0.47,view));
    rgb = mix(rgb,ramp.edge.rgb,0.67*ridge);
    rgb *= 0.968 + 0.047*smoothstep(-0.5,0.92,sun);
    float edge = 1.0-smoothstep(0.04,0.24,view);
    rgb *= 1.0-edge*0.19;
    return half4(half3(rgb),1);
}

vertex float4 coverVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid<<1)&2,vid&2);
    return float4(p*2-1,0,1);
}

fragment half4 anime(float4 coord [[position]], texture2d<half> sheet [[texture(0)]], constant Scene &s [[buffer(0)]]) {
    constexpr sampler lin(coord::normalized, address::clamp_to_zero, filter::linear);
    float2 p = (coord.xy - s.sprite.xy) / s.sprite.z;
    p.y = (p.y - s.motion.y) / s.motion.x;
    p.x = (p.x - s.motion.z * p.y - s.motion.w) * s.sprite.w;
    float2 uv = p + float2(0.5, s.canvas.x);
    if (uv.x < 0 || uv.y < 0 || uv.x > 1 || uv.y > 1) return half4(0);
    uv = clamp(uv, s.canvas.yz, 1.0 - s.canvas.yz);
    return sheet.sample(lin, s.tile.xy + s.tile.zw * uv);
}

constant float2 circle[16] = {
    float2(1,0),float2(0.92388,0.38268),float2(0.70711,0.70711),float2(0.38268,0.92388),
    float2(0,1),float2(-0.38268,0.92388),float2(-0.70711,0.70711),float2(-0.92388,0.38268),
    float2(-1,0),float2(-0.92388,-0.38268),float2(-0.70711,-0.70711),float2(-0.38268,-0.92388),
    float2(0,-1),float2(0.38268,-0.92388),float2(0.70711,-0.70711),float2(0.92388,-0.38268)
};

fragment half4 contour(float4 coord [[position]], texture2d<half> body [[texture(0)]],constant Scene &s [[buffer(0)]]) {
    constexpr sampler tap(coord::pixel,address::clamp_to_zero,filter::linear);
    float2 p = coord.xy;
    half4 base = body.sample(tap,p);
    float width = s.pass.x;
    half4 result = base;
    if (width >= 0.1 && base.a <= 0.999h) {
        half border = 0;
        half keyline = 0;
        for (uint k=0;k<16;k++) {
            border=max(border,body.sample(tap,p+circle[k]*width).a);
            if ((k&1)==0) {
                border=max(border,body.sample(tap,p+circle[k]*(0.52*width)).a);
                keyline=max(keyline,body.sample(tap,p+circle[k]*min(1.7,width*.225)).a);
            }
        }
        half3 paper = mix(half3(1.0h,0.998h,0.988h),half3(0.074h,0.051h,0.11h),keyline*0.86h);
        half fill = border*(1.0h-base.a);
        result = half4(base.rgb+paper*fill,base.a+fill);
    }
    if (s.accent.z > 0) {
        float2 d = (p-s.accent.xy)/s.accent.z;
        if (s.sprite.w < 0) d.x = -d.x;
        float progress = s.accent.w;
        float dist = 2;
        int style = int(s.accentStyle.w + 0.5);
        if (style == 1) {
            float2 q = float2(d.x * 0.82, d.y * 1.28);
            float r1 = 0.38 + 0.58 * progress;
            float r2 = 0.22 + 0.42 * progress;
            dist = min(abs(length(q) - r1), abs(length(q) - r2) + 0.04);
        } else if (style == 2) {
            float ang = atan2(d.y, d.x);
            float r = 0.58 + 0.30 * progress;
            float arcMask = abs(ang + 0.35) < 1.05 ? 0.0 : 0.4;
            dist = abs(length(d) - r) + arcMask;
        } else if (style == 3) {
            float ang = atan2(d.y, d.x);
            for (int i = 0; i < 3; ++i) {
                float r = 0.36 + 0.22 * float(i) + 0.28 * progress;
                float a = abs(ang + 0.5) < 0.85 ? 0.0 : 0.35;
                dist = min(dist, abs(length(d) - r) + a);
            }
        } else if (style == 4) {
            float2 q = abs(d);
            float hex = max(q.x * 0.866025 + q.y * 0.5, q.y);
            float r = 0.45 + 0.42 * progress;
            dist = min(abs(hex - r), abs(hex - r * 0.68) + 0.03);
        } else if (style == 5) {
            float r = 0.48 + 0.44 * progress;
            float2 q = abs(d);
            float sp = pow(max(q.x, 1e-4), 0.62) + pow(max(q.y, 1e-4), 0.62);
            dist = abs(pow(sp, 1.0 / 0.62) - r);
        } else if (style == 6) {
            float2 dir = normalize(float2(0.86, -0.51));
            float t1 = clamp(dot(dir, d), -0.25 - 0.25 * progress, 0.68 + 0.35 * progress);
            float lineD = length(d - dir * t1);
            float dotD = length(d - dir * (0.52 + 0.32 * progress)) - 0.09 * (1.0 - 0.5 * progress);
            dist = min(lineD, max(dotD, 0.0));
        } else if (style == 7) {
            float r = 0.52 + 0.36 * progress;
            float c1 = abs(length(d) - r);
            float c2 = length(d - float2(0.22, -0.12));
            float moon = (c2 < r * 0.82) ? 0.35 : 0.0;
            dist = c1 + moon;
        } else {
            float radius = 0.54+0.34*progress;
            for (int i=0; i<5; ++i) {
                float rad = -0.29+0.92*float(i);
                float2 dir = float2(cos(rad),sin(rad));
                float2 ray = d-dir*clamp(dot(dir,d),radius,radius+0.28*(1-progress));
                dist = min(dist,length(ray));
            }
        }
        half opacity = half((1-smoothstep(0.081,0.143,dist))*(1-progress*progress));
        half3 accentRGB = half3(s.accentStyle.rgb);
        half3 tick = mix(accentRGB,half3(1),half(smoothstep(0.042,0.081,dist)));
        result = half4(tick*opacity,opacity) + result*(1.0h-opacity);
    }
    return result;
}

