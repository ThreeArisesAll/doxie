// Same column vectors and column-major memory layout as the CPU camera and rig.
cbuffer Scene : register(b0) {
    column_major float4x4 projection, spin;
    float4 eye, settings, accent, accent_style, tile, sprite, motion, canvas;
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
    float4 result=base;
    if(width>=.1&&base.a<=.999){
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
        result=base+float4(paper*fill,fill);
    }
    if(accent.z>0){
        float2 d=(p-accent.xy)/accent.z;
        if(sprite.w<0) d.x=-d.x;
        float progress=accent.w,dist=2;
        int style=int(accent_style.w+0.5);
        if(style==1){
            // Water ring ripple (dafeiyu)
            float2 q=float2(d.x*0.82,d.y*1.28);
            float r1=0.38+0.58*progress;
            float r2=0.22+0.42*progress;
            dist=min(abs(length(q)-r1),abs(length(q)-r2)+0.04);
        } else if(style==2){
            // Single clean katana arc (claude / glm)
            float ang=atan2(d.y,d.x);
            float r=0.58+0.30*progress;
            float arcMask=abs(ang+0.35)<1.05?0.0:0.4;
            dist=abs(length(d)-r)+arcMask;
        } else if(style==3){
            // Three folding-fan rib arcs (qwen)
            float ang=atan2(d.y,d.x);
            [unroll] for(int i=0;i<3;i++){
                float r=0.36+0.22*float(i)+0.28*progress;
                float a=abs(ang+0.5)<0.85?0.0:0.35;
                dist=min(dist,abs(length(d)-r)+a);
            }
        } else if(style==4){
            // Golden hexagonal shield (gpt)
            float2 q=abs(d);
            float hex=max(q.x*0.866025+q.y*0.5,q.y);
            float r=0.45+0.42*progress;
            dist=min(abs(hex-r),abs(hex-r*0.68)+0.03);
        } else if(style==5){
            // Concave four-pointed star burst (gemini)
            float r=0.48+0.44*progress;
            float2 q=abs(d);
            float s=pow(max(q.x,1e-4),0.62)+pow(max(q.y,1e-4),0.62);
            dist=abs(pow(s,1.0/0.62)-r);
        } else if(style==6){
            // Rapier thrust point + piercing line (grok)
            float2 dir=normalize(float2(0.86,-0.51));
            float t1=clamp(dot(dir,d),-0.25-0.25*progress,0.68+0.35*progress);
            float lineD=length(d-dir*t1);
            float dotD=length(d-dir*(0.52+0.32*progress))-0.09*(1.0-0.5*progress);
            dist=min(lineD,max(dotD,0.0));
        } else if(style==7){
            // Crescent moon arc + prism sparkle (kimi)
            float r=0.52+0.36*progress;
            float c1=abs(length(d)-r);
            float c2=length(d-float2(0.22,-0.12));
            float moon=(c2<r*0.82)?0.35:0.0;
            dist=c1+moon;
        } else {
            // Classic 5-ray impact (biscuit / workercat / doubao)
            float radius=.54+.34*progress;
            [unroll] for(int i=0;i<5;i++){
                float rad=-.29+.92*float(i);
                float2 dir=float2(cos(rad),sin(rad));
                float2 ray=d-dir*clamp(dot(dir,d),radius,radius+.28*(1-progress));
                dist=min(dist,length(ray));
            }
        }
        float opacity=(1-smoothstep(.081,.143,dist))*(1-progress*progress);
        float3 tick=lerp(accent_style.rgb,float3(1,1,1),smoothstep(.042,.081,dist));
        // Draw tap accent over foreground so waist/paw impacts are never occluded by character body
        result=float4(tick*opacity,opacity)+result*(1-opacity);
    }
    // Resolved coverage, atlas, paper and ray contributions are already premultiplied.
    return finishColor(result);
}
