/// Renders the beige monitor of the landing page, with a transparent background.
///
///     monitor <picture.png> <pixels per unit>
import AppKit
import Metal
let src = """
#include <metal_stdlib>
using namespace metal;
struct U { float2 res; float2 center; float unit; int grid; };
static float h2(float2 p){ float3 q=fract(float3(p.xyx)*0.1031); q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z); }
static float n2(float2 p){ float2 i=floor(p),f=fract(p),u=f*f*(3-2*f); return mix(mix(h2(i),h2(i+float2(1,0)),u.x),mix(h2(i+float2(0,1)),h2(i+1),u.x),u.y); }
static float rbox(float3 p,float3 b,float r){ float3 d=abs(p)-b+r; return length(max(d,0.0))+min(max(d.x,max(d.y,d.z)),0.0)-r; }
static float rrect(float2 p,float2 b,float r){ float2 d=abs(p)-b+r; return length(max(d,0.0))+min(max(d.x,d.y),0.0)-r; }
static float smax(float a,float b,float k){ float h=max(k-abs(a-b),0.0)/k; return max(a,b)+h*h*k*0.25; }
static float smin(float a,float b,float k){ return -smax(-a,-b,k); }
struct Hit{ float d; int m; };
constant float2 openAt = float2(0,0.75);
constant float2 openHalf = float2(6.55,4.55);
static Hit scene(float3 p){
  // m: 1 plastic, 2 glass, 3 dark gap, 4 lamp, 5 knob
  float3 q=p; float taper=1.0+0.012*(p.z);
  float body=rbox(float3(q.x/ (1.0+0.0*taper),q.y,q.z+2.0),float3(8.2,6.5,2.2),0.62);
  float back=rbox(q+float3(0,-0.2,6.0),float3(7.2,5.6,3.0),1.4);
  body=smin(body,back,0.6);
  // the sloped frame around the glass
  float in=rrect(p.xy-openAt,openHalf,0.75);
  float depth=0.2-p.z;                       // 0 at the front
  float cut=in-0.42+depth*0.42;              // narrower further in
  body=smax(body,-max(cut*0.9,-(p.z+1.05)),0.16);
  // a shallow step around the frame
  float ring=abs(rrect(p.xy-openAt,openHalf+0.78,1.1))-0.035;
  body=max(body,-max(ring,-(p.z-0.12)));
  // grooves under the glass
  for(int i=0;i<5;i++){ float y=-5.0-0.17*i; float g=max(abs(p.y-y)-0.042,abs(p.x+4.6)-2.2); body=max(body,-max(g,-(p.z-0.05))); }
  // the lip where front and back shell meet
  body=max(body,-max(abs(p.z+1.5)-0.035,-(rrect(p.xy,float2(8.12,6.42),0.55))));
  Hit h={body*0.8,1};
  // bulging glass
  float glass=length(p-float3(openAt,-60.40))-60.0; glass=max(glass,in-0.25);
  if(glass<h.d) h={glass,2};
  // knobs, button and lamp
  float3 k=p-float3(0,-5.35,0.2);
  for(int i=0;i<2;i++){ float3 a=k-float3(1.1+1.15*i,0,0); float c=max(length(a.xy)-0.34-0.012*sin(atan2(a.y,a.x)*22),abs(a.z)-0.26); c=smax(c,length(a)-0.44,0.06); if(c*0.8<h.d) h={c*0.8,5}; }
  float b=rbox(k-float3(5.9,0,0),float3(0.62,0.34,0.17),0.12); if(b<h.d) h={b,5};
  float l=length((k-float3(4.65,0,-0.05))*float3(1,1,1))-0.15; if(l<h.d) h={l,4};
  // neck and foot
  float neck=rbox(p-float3(0,-7.0,-3.2),float3(3.0,1.0,2.0),0.5); 
  float2 fp=float2(p.x/5.4,(p.z+2.6)/3.9); float foot=max((length(fp)-1.0)*3.6,abs(p.y+7.75)-0.30); foot=smax(foot,abs(p.y+7.75)-0.30,0.3);
  float st=smin(neck,foot,0.5)*0.8; if(st<h.d) h={st,1};
  return h;
}
static float3 normalAt(float3 p){ float2 e=float2(1,-1)*0.004; return normalize(e.xyy*scene(p+e.xyy).d+e.yyx*scene(p+e.yyx).d+e.yxy*scene(p+e.yxy).d+e.xxx*scene(p+e.xxx).d); }
kernel void draw(device float4 *out [[buffer(0)]], constant U &u [[buffer(1)]], uint2 id [[thread_position_in_grid]]){
  float4 sum=0; float3 L=normalize(float3(-0.42,0.62,0.72));
  for(int s=0;s<u.grid*u.grid;s++){
    float2 a=(float2(s%u.grid,s/u.grid)+0.5)/u.grid;
    float2 px=(float2(id)+a-u.center)/u.unit; px.y=-px.y;
    float3 ro=float3(0,1.2,62), target=float3(px,0.2); float3 rd=normalize(target-ro);
    float t=52; int m=0; float3 p;
    for(int i=0;i<150;i++){ p=ro+rd*t; Hit h=scene(p); if(h.d<0.0015){ m=h.m; break; } t+=h.d; if(t>78) break; }
    if(m==0) continue;
    float3 n=normalAt(p);
    float sh=1, d=0.05; float jitter=h2(float2(id)+s*7.1);
    for(int i=0;i<34;i++){ float f=scene(p+n*0.02+L*(d+0.02*jitter)).d; sh=min(sh,0.5+0.5*f/(0.16*d+0.004)); d+=clamp(f,0.04,0.5); if(sh<0||d>9) break; }
    sh=smoothstep(0.0,1.0,clamp(sh,0.0,1.0));
    float ao=0; for(int i=1;i<=5;i++){ float r=0.16*i*i*0.5; ao+=(r-scene(p+n*r).d)/r*0.2; } ao=clamp(1-0.75*ao,0.0,1.0);
    float dif=max(dot(n,L),0.0), up=0.5+0.5*n.y; float3 r=reflect(rd,n);
    float3 c;
    if(m==2){
      float2 g=(p.xy-openAt)/openHalf;
      c=mix(float3(0.030,0.085,0.090),float3(0.012,0.038,0.044),smoothstep(0.2,1.3,length(g)));
      float pane=smoothstep(0.10,0.0,abs(rrect(r.xy*1.0-float2(-0.33,0.36),float2(0.14,0.10),0.03))-0.0)*0;
      c+=0.045*smoothstep(0.9,-0.6,g.x*0.55-g.y*0.8+0.7)*smoothstep(1.25,0.4,length(g))+pane;
      c*=mix(0.45,1.0,ao);
    } else {
      float3 base= m==5 ? float3(0.775,0.735,0.635) : float3(0.865,0.825,0.725);
      // plastic that has yellowed a little, with a fine grain
      base*=mix(float3(1),float3(1.0,0.965,0.88),0.55*n2(p.xy*0.22+3)+0.25*smoothstep(2.0,7.0,p.y));
      base*=0.985+0.03*n2(p.xy*34+p.z*30);
      if(m==4){ base=float3(0.35,0.86,0.42); c=base*(0.75+0.5*dif)+0.4*pow(max(dot(r,L),0.0),30.0); }
      else { c=base*(float3(0.56,0.575,0.60)*(0.62+0.38*up)*ao+float3(0.80,0.765,0.70)*dif*sh*mix(0.6,1.0,ao)); c+=0.05*pow(max(dot(r,L),0.0),14.0)*sh; }
    }
    sum+=float4(pow(max(c,0.0),1.0),1);
  }
  out[id.y*uint(u.res.x)+id.x]=sum/float(u.grid*u.grid);
}
"""
struct U { var res: SIMD2<Float>; var center: SIMD2<Float>; var unit: Float; var grid: Int32 }
let unit: Float = Float(CommandLine.arguments[2])!
let W = Int(16.9 * unit), H = Int(15.3 * unit)
let dev = MTLCreateSystemDefaultDevice()!, q = dev.makeCommandQueue()!
let lib: MTLLibrary; do { lib = try dev.makeLibrary(source: src, options: nil) } catch { print(error); exit(1) }
let pipe = try! dev.makeComputePipelineState(function: lib.makeFunction(name: "draw")!)
let buf = dev.makeBuffer(length: W * H * 16, options: .storageModeShared)!
let cy = Float(6.85) * unit
var u = U(res: SIMD2(Float(W), Float(H)), center: SIMD2(Float(W) / 2, cy), unit: unit, grid: 3)
let cb = q.makeCommandBuffer()!, e = cb.makeComputeCommandEncoder()!
e.setComputePipelineState(pipe); e.setBuffer(buf, offset: 0, index: 0); e.setBytes(&u, length: MemoryLayout<U>.stride, index: 1)
e.dispatchThreads(MTLSize(width: W, height: H, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); e.endEncoding(); cb.commit(); cb.waitUntilCompleted()
let px = buf.contents().bindMemory(to: SIMD4<Float>.self, capacity: W * H)
var bytes = [UInt8](repeating: 0, count: W * H * 4)
for i in 0..<W * H { for c in 0..<4 { bytes[i * 4 + c] = UInt8(max(0, min(255, px[i][c] * 255 + 0.5))) } }
let im = CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
try! NSBitmapImageRep(cgImage: im).representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
// the glass, as parts of the picture
let l = (Float(W) / 2 - 6.55 * unit) / Float(W), t = (cy - (0.75 + 4.55) * unit) / Float(H)
print(W, H, "left", l, "top", t, "width", 13.1 * unit / Float(W), "height", 9.1 * unit / Float(H), cb.error as Any)
