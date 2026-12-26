// Same column vectors and column-major memory layout as the CPU camera and rig.
cbuffer Scene : register(b0) {
    column_major float4x4 projection, spin;
    float4 eye, settings, accent, tile, sprite, motion, canvas;
    column_major float4x4 bones[64];
};
struct Ramp { float4 low,base,high,edge; };
cbuffer Palette : register(b1) { Ramp materials[512]; };
Texture2D body : register(t0);
SamplerState linearZero : register(s0);

struct Vertex { float4 p:POSITION; float4 n:NORMAL; float4 w:BLENDWEIGHT; uint4 ids:BLENDINDICES; };
struct Fragment { float4 clip:SV_Position; float3 normal:NORMAL; nointerpolation uint material:TEXCOORD; };
Fragment shapeVertex(Vertex v) {
    float4x4 pose = bones[v.ids.x]*v.w.x + bones[v.ids.y]*v.w.y + bones[v.ids.z]*v.w.z + bones[v.ids.w]*v.w.w;
    Fragment f;
    f.clip = mul(projection,mul(pose,float4(v.p.xyz,1)));
    f.normal = mul(spin,mul(pose,float4(v.n.xyz,0))).xyz;
    f.material = uint(v.p.w);
    return f;
}
float4 coat(Fragment f):SV_Target {
    if(settings.w>1.5) return float4(.09,.16,.25,1);
    if(settings.w>.5) return float4(.80,.86,.88,1);
    float3 n=normalize(f.normal);
    float sun=dot(n,normalize(float3(-.34,-.48,.92)));
    float view=max(0,dot(n,eye.xyz));
    Ramp ramp=materials[f.material];
    float t=clamp(fwidth(sun)*.55,.015,.105);
    float shade=smoothstep(-.18-t,-.18+t,sun);
    float lit=smoothstep(.61-t,.61+t,sun);
    float3 rgb=lerp(ramp.low.rgb,ramp.base.rgb,shade);
    rgb=lerp(rgb,ramp.high.rgb,lit*.80);
    float ridge=smoothstep(.57,.87,n.z)*(1-smoothstep(.21,.47,view));
    rgb=lerp(rgb,ramp.edge.rgb,.67*ridge);
    rgb*=.968+.047*smoothstep(-.5,.92,sun);
    rgb*=1-(1-smoothstep(.04,.24,view))*.19;
    return float4(rgb,1);
}
float4 coverVertex(uint id:SV_VertexID):SV_Position {
    return float4(float2((id<<1)&2,id&2)*2-1,0,1);
}
float4 anime(float4 coord:SV_Position):SV_Target {
    float2 p=(coord.xy-sprite.xy)/sprite.z;
    p.y=(p.y-motion.y)/motion.x;
    p.x=(p.x-motion.z*p.y-motion.w)*sprite.w;
    float2 uv=p+float2(.5,canvas.x);
    if(any(uv<0)||any(uv>1))return 0;
    uv=clamp(uv,canvas.yz,1-canvas.yz);
    return body.SampleLevel(linearZero,tile.xy+tile.zw*uv,0);
}
static const float2 circle[16]={
 float2(1,0),float2(.92388,.38268),float2(.70711,.70711),float2(.38268,.92388),
 float2(0,1),float2(-.38268,.92388),float2(-.70711,.70711),float2(-.92388,.38268),
 float2(-1,0),float2(-.92388,-.38268),float2(-.70711,-.70711),float2(-.38268,-.92388),
 float2(0,-1),float2(.38268,-.92388),float2(.70711,-.70711),float2(.92388,-.38268)};
float4 sampleBody(float2 p){return body.SampleLevel(linearZero,p*settings.yz,0);}
float4 finishColor(float4 p) {
    if(canvas.w>=0)return p*canvas.w;
    p*=-canvas.w;
    return float4(p.rgb+(1-p.a)*float3(.078,.078,.086),1);
}
float4 contour(float4 coord:SV_Position):SV_Target {
    float2 p=coord.xy;
    float4 base=sampleBody(p);
    float width=settings.x;
    if(width<.1||base.a>.999)return finishColor(base);
    float border=0,keyline=0;
    [unroll] for(uint k=0;k<16;k++){
        border=max(border,sampleBody(p+circle[k]*width).a);
        if((k&1)==0){
            border=max(border,sampleBody(p+circle[k]*(.52*width)).a);
            keyline=max(keyline,sampleBody(p+circle[k]*min(1.7,width*.225)).a);
        }
    }
    float3 paper=lerp(float3(1,.998,.988),float3(.074,.051,.11),keyline*.86);
    float fill=border*(1-base.a);
    float4 result=base+float4(paper*fill,fill);
    if(accent.z>0){
        float2 d=(p-accent.xy)/accent.z;
        float progress=accent.w,radius=.54+.34*progress,dist=2;
        [unroll] for(int i=0;i<5;i++){
            float rad=-.29+.92*float(i);
            float2 dir=float2(cos(rad),sin(rad));
            float2 ray=d-dir*clamp(dot(dir,d),radius,radius+.28*(1-progress));
            dist=min(dist,length(ray));
        }
        float opacity=(1-smoothstep(.081,.143,dist))*(1-progress*progress);
        float3 tick=lerp(float3(.133,.084,.14),float3(1,1,1),smoothstep(.042,.081,dist));
        result+=float4(tick*opacity,opacity)*(1-result.a);
    }
    // Resolved coverage, atlas, paper and ray contributions are already premultiplied.
    return finishColor(result);
}
