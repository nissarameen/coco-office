import * as THREE from 'three';
import {OrbitControls} from 'coco/orbit';
import {GLTFLoader} from 'coco/gltf';
import {RoomEnvironment} from 'coco/roomenv';

const $=s=>document.querySelector(s);
const stage=$('#stage'),bubbleLayer=$('#bubbles');
const mobile=matchMedia('(max-width: 800px)').matches||matchMedia('(pointer: coarse)').matches||navigator.deviceMemory&&navigator.deviceMemory<=4;
const quality=new URLSearchParams(location.search).get('q')||(mobile?'mobile':'desktop');
const hq=quality==='desktop';
const scene=new THREE.Scene();scene.background=new THREE.Color('#dce6e5');scene.fog=new THREE.Fog('#dce6e5',75,210);
const renderer=new THREE.WebGLRenderer({antialias:!mobile,powerPreference:mobile?'low-power':'high-performance'});
const maxRatio=Math.min(devicePixelRatio,hq?1.5:1.5);let pixelRatio=Math.min(devicePixelRatio,hq?1.5:1.25);renderer.setPixelRatio(pixelRatio);renderer.setSize(innerWidth,innerHeight);
renderer.outputColorSpace=THREE.SRGBColorSpace;renderer.toneMapping=THREE.ACESFilmicToneMapping;renderer.toneMappingExposure=1.05;
renderer.shadowMap.enabled=true;renderer.shadowMap.type=hq?THREE.PCFSoftShadowMap:THREE.PCFShadowMap;renderer.shadowMap.autoUpdate=false;renderer.localClippingEnabled=true;stage.append(renderer.domElement);
{const pmrem=new THREE.PMREMGenerator(renderer);scene.environment=pmrem.fromScene(new RoomEnvironment(renderer),.04).texture;pmrem.dispose()}
const perspective=new THREE.PerspectiveCamera(48,innerWidth/innerHeight,.05,500);
const ortho=new THREE.OrthographicCamera(-18,18,12,-12,.05,500);let camera=perspective;
const controls=new OrbitControls(camera,renderer.domElement);controls.enableDamping=true;controls.maxPolarAngle=Math.PI*.49;controls.minDistance=1.5;controls.maxDistance=180;
const sun=new THREE.DirectionalLight('#fff1dc',2.6);sun.castShadow=true;sun.shadow.mapSize.set(hq?4096:2048,hq?4096:2048);sun.shadow.bias=-.0006;sun.shadow.normalBias=.06;sun.shadow.radius=hq?3:1;scene.add(sun,sun.target);
const hemi=new THREE.HemisphereLight('#dfeeff','#b3ab98',.55);scene.add(hemi);
let sunAngle=120*Math.PI/180;
function placeSun(){const b=modelBounds||new THREE.Box3(new THREE.Vector3(-1,0,-1),new THREE.Vector3(1,1,1));const c=b.getCenter(new THREE.Vector3()),size=b.getSize(new THREE.Vector3());const r=Math.max(size.x,size.z)*.5+4;sun.target.position.copy(c);sun.position.set(c.x+r*1.4*Math.cos(sunAngle),c.y+r*1.5,c.z+r*1.4*Math.sin(sunAngle));const sc=sun.shadow.camera;sc.left=sc.bottom=-r*1.05;sc.right=sc.top=r*1.05;sc.near=.5;sc.far=r*5;sc.updateProjectionMatrix();sun.target.updateMatrixWorld();renderer.shadowMap.needsUpdate=true}
$('#sun').oninput=()=>{sunAngle=Number($('#sun').value)*Math.PI/180;placeSun()};
$('#exposure').oninput=()=>renderer.toneMappingExposure=Number($('#exposure').value)/100;
let mode='exterior',floor=1,model,manifest,modelBounds,currentModelKey='',loadToken=0,enabledBubbles=true,tour=null,walkYaw=0,walkPitch=0,last=performance.now(),lastFrame=0;
const keys=new Set(),clipPlane=new THREE.Plane(new THREE.Vector3(0,-1,0),1000);
const upperPlane=new THREE.Plane(new THREE.Vector3(0,1,0),-6.2);
renderer.domElement.addEventListener('webglcontextlost',e=>{e.preventDefault();$('#gpuFallback').hidden=false;status('การแสดงผล 3 มิติหยุดทำงานบนอุปกรณ์นี้')});
const sheetLabels=['ID-101 · เฟอร์นิเจอร์ชั้น 1','ID-102 · เฟอร์นิเจอร์ชั้น 2','ID-103 · เฟอร์นิเจอร์ชั้น 3','EL-101 · แสงสว่างชั้น 1','EL-102 · แสงสว่างชั้น 2','EL-103 · แสงสว่างชั้น 3','EP-101 · เต้ารับชั้น 1','EP-102 · เต้ารับชั้น 2','EP-103 · เต้ารับชั้น 3','AC-101 · ปรับอากาศชั้น 1','AC-102 · ปรับอากาศชั้น 2','AC-103 · ปรับอากาศชั้น 3'];
const spaces={
1:[['ห้องน้ำ',.1,.15,.26,.32],['ประชุมใหญ่',.08,.72,.28,.6],['ห้องประชุมย่อย 1',.3,.76,.38,.58],['ห้องประชุมย่อย 2',.48,.76,.47,.58],['ห้องประชุมย่อย 3',.68,.76,.57,.58],['ห้องประชุมย่อย 4',.83,.76,.66,.58],['ประชุมส่วนกลาง',.72,.4,.59,.45],['Semi-outdoor',.7,.16,.53,.32],['บันไดกลาง',.48,.19,.45,.33]],
2:[['ห้องประชุม',.18,.22,.3,.3],['พื้นที่สัมมนา',.62,.65,.55,.56],['บันได Outdoor',.48,.2,.45,.32],['พื้นที่ภายนอก',.94,.54,.71,.49],['พื้นที่พักผ่อน',.35,.25,.36,.3]],
3:[['ห้องส่วนตัว',.2,.25,.3,.31],['ห้องทำงาน',.36,.38,.39,.39],['ห้องนั่งเล่น',.25,.74,.36,.57],['ดาดฟ้า Outdoor',.66,.58,.58,.54],['บันได Outdoor',.48,.2,.45,.32]]
};

function status(s){$('#status').textContent=s}
function spatialBounds(){if(currentModelKey.startsWith('floor')&&modelBounds)return [[modelBounds.min.x,modelBounds.min.y,modelBounds.min.z],[modelBounds.max.x,modelBounds.max.y,modelBounds.max.z]];return manifest.structureBounds}
function layerHeight(f){const b=spatialBounds();return currentModelKey.startsWith('floor')?b[0][1]:b[0][1]+(f-1)*3.15}
function cutHeight(f){return layerHeight(f)+3.15}
function worldPoint(rx,rz,f){const b=spatialBounds();return new THREE.Vector3(THREE.MathUtils.lerp(b[0][0],b[1][0],rx),layerHeight(f)+1.65,THREE.MathUtils.lerp(b[0][2],b[1][2],rz))}
function frameModel(){const b=modelBounds.clone(),size=b.getSize(new THREE.Vector3()),center=b.getCenter(new THREE.Vector3());camera=mode==='iso'?ortho:perspective;controls.object=camera;controls.enabled=true;controls.target.copy(center);const aspect=innerWidth/innerHeight,d=Math.max(size.x,size.z)*1.2*(mobile?Math.max(1,.9/aspect):1);camera.position.set(center.x+d*.62,center.y+d*.55,center.z+d*.8);if(camera===ortho){const s=Math.max(size.x,size.z)*.7;ortho.left=-s*aspect;ortho.right=s*aspect;ortho.top=s;ortho.bottom=-s;ortho.updateProjectionMatrix()}camera.lookAt(center);controls.update()}
function frameFloor(){const b=spatialBounds(),center=new THREE.Vector3((b[0][0]+b[1][0])/2,(b[0][1]+b[1][1])/2,(b[0][2]+b[1][2])/2);camera=ortho;controls.object=camera;controls.enabled=true;controls.target.copy(center);const span=Math.max(b[1][0]-b[0][0],b[1][2]-b[0][2])*.68;camera.position.copy(center).add(new THREE.Vector3(span*.65,span*.85,span*.75));ortho.left=-span*innerWidth/innerHeight;ortho.right=span*innerWidth/innerHeight;ortho.top=span;ortho.bottom=-span;ortho.updateProjectionMatrix();camera.lookAt(center);controls.update()}
function look(){camera.rotation.order='YXZ';camera.rotation.y=walkYaw;camera.rotation.x=walkPitch;camera.rotation.z=0}
function moveToRoom(){const i=$('#roomSelect').selectedIndex,room=spaces[floor][Math.max(0,i)];const p=worldPoint(room[1],room[2],floor);camera=perspective;controls.object=camera;controls.enabled=false;camera.position.copy(p);walkYaw=Math.PI*.8;walkPitch=0;look();status(`ชั้น ${floor} · ${room[0]} · กล้องระดับสายตา`)}
function rebuildRoomSelect(){const select=$('#roomSelect');select.replaceChildren(...spaces[floor].map((r,i)=>{const o=document.createElement('option');o.value=i;o.textContent=r[0];return o}));select.onchange=()=>{tour=null;moveToRoom()}}
function renderPlan(){const i=floor.toString().padStart(2,'0');$('#planImage').src=`./construction/plan-page-${i}.png`;$('#planTitle').textContent=sheetLabels[floor-1];status(`แบบก่อสร้าง · ${sheetLabels[floor-1]}`);requestAnimationFrame(updateBubbles)}
function updateBubbles(){bubbleLayer.replaceChildren();if(!enabledBubbles||!['plan','iso'].includes(mode))return;const rect=$('#planImage').getBoundingClientRect();for(const [name,x,z,px,py] of spaces[floor]){const el=document.createElement('div');el.className='bubble';el.textContent=name;let sx,sy;if(mode==='plan'){sx=rect.left+rect.width*px;sy=rect.top+rect.height*py}else{const p=worldPoint(x,z,floor);p.y=layerHeight(floor)+.8;p.project(camera);if(p.z< -1||p.z>1)continue;sx=(p.x*.5+.5)*innerWidth;sy=(-p.y*.5+.5)*innerHeight}if(sx<5||sx>innerWidth-5||sy<5||sy>innerHeight-5)continue;el.style.left=sx+'px';el.style.top=sy+'px';bubbleLayer.append(el)}}
async function setMode(next){tour=null;mode=next;if(document.pointerLockElement)document.exitPointerLock();document.querySelectorAll('[data-mode]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.mode===mode)));const plan=mode==='plan';$('#stage').style.visibility=plan?'hidden':'visible';$('#plans').style.display=plan?'flex':'none';$('#planInfo').style.display=plan?'block':'none';$('#settings').style.display=plan?'none':'block';$('#tourbar').style.display=['walk','tour'].includes(mode)?'flex':'none';$('#floor').disabled=mode==='exterior';if(plan){renderPlan();return}const desired=mode==='exterior'?'exterior':floor===3?'base':`floor${floor}`;if(desired!==currentModelKey)await activateModel(desired);clipPlane.constant=mode==='exterior'?1000:cutHeight(floor);const clipped=currentModelKey==='base'&&mode!=='exterior';model?.traverse(m=>{if(m.isMesh){const materials=Array.isArray(m.material)?m.material:[m.material];for(const material of materials){material.clippingPlanes=m.userData.oldUpper?[upperPlane]:clipped?[clipPlane]:[];material.needsUpdate=true}}});renderer.shadowMap.needsUpdate=true;if(mode==='exterior'){frameModel();status('โมเดล SketchUp ล่าสุด · มุมภายนอก')}else if(mode==='iso'){frameFloor();status(`โมเดล SketchUp ล่าสุด · ชั้น ${floor}`)}else{rebuildRoomSelect();moveToRoom()}updateBubbles()}
document.querySelectorAll('[data-mode]').forEach(b=>b.onclick=()=>setMode(b.dataset.mode));
$('#floor').onchange=()=>{floor=Number($('#floor').value);setMode(mode)};
$('#reset').onclick=()=>setMode(mode);
$('#bubbleToggle').onclick=()=>{enabledBubbles=!enabledBubbles;$('#bubbleToggle').textContent='ป้ายพื้นที่: '+(enabledBubbles?'เปิด':'ปิด');$('#bubbleToggle').setAttribute('aria-pressed',String(enabledBubbles));updateBubbles()};
$('#playTour').onclick=()=>{if(mode!=='tour')setMode('tour');const i=$('#roomSelect').selectedIndex,room=spaces[floor][Math.max(i,0)],p=worldPoint(room[1],room[2],floor);tour={start:performance.now(),center:p.clone(),base:p.clone().add(new THREE.Vector3(-.9,0,-.6))};camera.position.copy(tour.base);status(`กำลังพาชม ${room[0]} · กล้องระดับสายตา`)};
$('#prevRoom').onclick=()=>{const s=$('#roomSelect');s.selectedIndex=(s.selectedIndex-1+s.options.length)%s.options.length;moveToRoom()};
$('#nextRoom').onclick=()=>{const s=$('#roomSelect');s.selectedIndex=(s.selectedIndex+1)%s.options.length;moveToRoom()};
$('#walkStart').onclick=async()=>{try{await renderer.domElement.requestPointerLock()}catch{status('ลากบนภาพเพื่อมองรอบตัว')}};
document.addEventListener('pointerlockchange',()=>{$('#reticle').style.display=document.pointerLockElement?'block':'none';$('#walkStart').textContent=document.pointerLockElement?'Esc คืนเมาส์':'คลิกเพื่อเดิน'});
document.addEventListener('mousemove',e=>{if(document.pointerLockElement!==renderer.domElement||!['walk','tour'].includes(mode))return;tour=null;walkYaw-=e.movementX*.0025;walkPitch=THREE.MathUtils.clamp(walkPitch-e.movementY*.0025,-1.25,1.25);look()});
document.addEventListener('keydown',e=>{keys.add(e.key.toLowerCase());if(e.key==='Escape')tour=null});document.addEventListener('keyup',e=>keys.delete(e.key.toLowerCase()));
renderer.domElement.addEventListener('pointermove',e=>{if(document.pointerLockElement||!['walk','tour'].includes(mode)||e.buttons!==1)return;tour=null;walkYaw-=e.movementX*.004;walkPitch=THREE.MathUtils.clamp(walkPitch-e.movementY*.004,-1.25,1.25);look()});
$('#sheetsButton').onclick=()=>$('#sheets').showModal();$('#aboutButton').onclick=()=>$('#about').showModal();$('#planSheet').onclick=()=>showSheet(floor-1);document.querySelectorAll('[data-close]').forEach(b=>b.onclick=()=>$('#'+b.dataset.close).close());
function showSheet(i){$('#sheetTitle').textContent=sheetLabels[i];$('#sheetImage').src=`./construction/plan-page-${String(i+1).padStart(2,'0')}.png`;$('#sheetLarge').showModal()}
$('#sheetGrid').replaceChildren(...sheetLabels.map((label,i)=>{const b=document.createElement('button'),img=document.createElement('img'),span=document.createElement('span');img.loading='lazy';img.src=`./construction/plan-page-${String(i+1).padStart(2,'0')}.png`;img.alt=label;span.textContent=label;b.append(img,span);b.onclick=()=>showSheet(i);return b}));
onresize=()=>{renderer.setSize(innerWidth,innerHeight);perspective.aspect=innerWidth/innerHeight;perspective.updateProjectionMatrix();if(!manifest)return;if(mode==='iso')frameFloor();else if(mode==='exterior')frameModel();updateBubbles()};

// PBR look for SketchUp materials: roughness/metalness per material type, bump from each
// material's own colour texture (no extra download) and a small world-space plaster grain
// for untextured walls. Environment reflections come from the procedural RoomEnvironment.
const materialTypes=[
 ['glass',/glass|translucent|กระจก|^material_7$|fixed glass/],
 ['glassBlock',/^material_8/],
 ['metal',/chrome|steel|alumin|metal|^hrt_gold|wire|screw|corrogated|seamed/],
 ['roof',/^_color_a07_$|darkorange|roof/],
 ['masonry',/breeze|brick(?! wall plaster)|^color_a02|^material_3(_6)?$|terracotta/],
 ['tile',/^color_f08|blacktop|^__auto_24$|^color_c04$|sandedonyx|tile|ceramic|porcelain|กระเบื้อง|สุขภัณฑ์/],
 ['concreteFloor',/polished_concrete_old/],
 ['wood',/wood|veneer|madeira|formica|^_1$|^color_g03|^hrt_gold1_$/],
 ['grass',/grass|^ground1$/],
 ['fabric',/camurca|cardboard|fabric|cloth/],
 ['plaster',/polished_concrete_new|plaster|ivory|^material$|^color_00[01]$|^color_m0[01]$|^color_c01$|ghostwhite|concrete|cement/]
];
// roughness, metalness, bump strength (texture), env reflection strength, plaster grain
const typeLook={
 glass:{r:.04,m:0,bump:0,env:1.2},
 glassBlock:{r:.12,m:0,bump:.6,env:1},
 metal:{r:.32,m:.85,bump:.15,env:1},
 roof:{r:.78,m:0,bump:2.2,env:.3},
 masonry:{r:.88,m:0,bump:1.6,env:.35,grain:1.0},
 tile:{r:.2,m:0,bump:.7,env:.9},
 concreteFloor:{r:.38,m:0,bump:.6,env:.75},
 wood:{r:.5,m:0,bump:.55,env:.6},
 grass:{r:.97,m:0,bump:1.4,env:.15},
 fabric:{r:.95,m:0,bump:.6,env:.2},
 plaster:{r:.9,m:0,bump:.9,env:.4,grain:1.0},
 other:{r:.7,m:0,bump:.35,env:.5}
};
function materialType(name){name=(name||'').toLowerCase();for(const [type,re] of materialTypes)if(re.test(name))return type;return 'other'}
const grainChunk=`
float cocoHash(vec3 p){p=fract(p*.3183099+.1);p*=17.;return fract(p.x*p.y*p.z*(p.x+p.y+p.z));}
float cocoNoise(vec3 x){vec3 i=floor(x),f=fract(x);f=f*f*(3.-2.*f);
 return mix(mix(mix(cocoHash(i),cocoHash(i+vec3(1,0,0)),f.x),mix(cocoHash(i+vec3(0,1,0)),cocoHash(i+vec3(1,1,0)),f.x),f.y),
            mix(mix(cocoHash(i+vec3(0,0,1)),cocoHash(i+vec3(1,0,1)),f.x),mix(cocoHash(i+vec3(0,1,1)),cocoHash(i+vec3(1,1,1)),f.x),f.y),f.z);}
const mat3 cocoRot=mat3(.788,-.4,.468,.536,.818,-.21,-.3,.414,.859);
float cocoHeight(vec3 p){p=cocoRot*p;return cocoNoise(p*COCO_FREQ)${hq?'+.5*cocoNoise(p*COCO_FREQ*2.7+3.1)':''};}
`;
function addGrain(material,strength){
 material.onBeforeCompile=shader=>{
  shader.uniforms.cocoGrain={value:strength};
  shader.vertexShader=shader.vertexShader.replace('#include <common>','#include <common>\nvarying vec3 vCocoWorld;').replace('#include <project_vertex>',`#include <project_vertex>
 {vec4 cw=vec4(transformed,1.);
 #ifdef USE_INSTANCING
 cw=instanceMatrix*cw;
 #endif
 vCocoWorld=(modelMatrix*cw).xyz;}`);
  shader.fragmentShader=shader.fragmentShader.replace('#include <common>','#include <common>\nvarying vec3 vCocoWorld;\nuniform float cocoGrain;\n#define COCO_FREQ 9.0\n'+grainChunk).replace('#include <normal_fragment_maps>',`#include <normal_fragment_maps>
 {float e=.012;float h0=cocoHeight(vCocoWorld);
  vec3 g=vec3(cocoHeight(vCocoWorld+vec3(e,0,0))-h0,cocoHeight(vCocoWorld+vec3(0,e,0))-h0,cocoHeight(vCocoWorld+vec3(0,0,e))-h0)/e;
  float foot=length(fwidth(vCocoWorld))*COCO_FREQ;float fade=1.-smoothstep(.35,1.2,foot);
  vec3 gv=(viewMatrix*vec4(g,0.)).xyz;normal=normalize(normal-cocoGrain*.012*fade*(gv-dot(gv,normal)*normal));}`);
 };
 material.customProgramCacheKey=()=>'cocoGrain'+(hq?'hq':'lq');
}
function finishMaterials(target){const seen=new Set();target.traverse(mesh=>{if(!mesh.isMesh)return;const materials=Array.isArray(mesh.material)?mesh.material:[mesh.material];for(const material of materials){if(!material||seen.has(material))continue;seen.add(material);const type=materialType(material.name),look=typeLook[type];
 material.metalness=look.m;material.roughness=look.r;material.envMapIntensity=look.env;
 if(type==='glass'){material.color.lerp(new THREE.Color('#dff5fa'),.7);material.transparent=true;material.opacity=Math.min(material.opacity,.28);material.depthWrite=false;material.side=THREE.DoubleSide}
 else{if(material.map&&look.bump){material.bumpMap=material.map;material.bumpScale=look.bump}
  if(look.grain&&!material.transparent)addGrain(material,look.grain)}
 if(material.map)material.map.anisotropy=hq?8:4;material.needsUpdate=true}})}

function disposeModel(target){if(!target)return;const geometries=new Set(),materials=new Set(),textures=new Set();target.traverse(mesh=>{if(!mesh.isMesh)return;geometries.add(mesh.geometry);for(const material of Array.isArray(mesh.material)?mesh.material:[mesh.material]){materials.add(material);for(const t of [material.map,material.bumpMap,material.roughnessMap])if(t)textures.add(t)}});textures.forEach(t=>t.dispose());materials.forEach(m=>m.dispose());geometries.forEach(g=>g.dispose())}
function trimToUpper(root){root.updateMatrixWorld(true);const removed=[];root.traverse(mesh=>{if(mesh.isMesh&&new THREE.Box3().setFromObject(mesh).max.y<6.3)removed.push(mesh)});removed.forEach(mesh=>mesh.removeFromParent());root.traverse(mesh=>{if(mesh.isMesh)mesh.userData.oldUpper=true})}
async function readModel(key){const manifestFile=key==='base'?'./optimized-model-v5-manifest.json':key==='upper'?'./exterior-upper-v8-manifest.json':`./latest-${key}-v8-manifest.json`;const response=await fetch(manifestFile);if(!response.ok)throw Error('ไม่พบข้อมูลโมเดล');const nextManifest=await response.json();let loaded=0;const parts=await Promise.all(nextManifest.parts.map(async(n,i)=>{const part=await fetch('./'+n);if(!part.ok)throw Error(`ข้อมูลโมเดลส่วน ${i+1} โหลดไม่ได้`);const bytes=new Uint8Array(await part.arrayBuffer());loaded++;$('#loadingText').textContent=`กำลังโหลดโมเดล ${Math.round(loaded/nextManifest.parts.length*100)}%`;return bytes}));const zipped=new Uint8Array(parts.reduce((n,p)=>n+p.length,0));let off=0;for(const part of parts){zipped.set(part,off);off+=part.length}$('#loadingText').textContent='กำลังจัดรูปทรงและวัสดุ';const raw=await new Response(new Blob([zipped]).stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer();const gltf=await new GLTFLoader().parseAsync(raw,'');finishMaterials(gltf.scene);gltf.scene.traverse(mesh=>{if(mesh.isMesh){const m0=Array.isArray(mesh.material)?mesh.material[0]:mesh.material;mesh.castShadow=!m0.transparent&&!/grass|ground/i.test(m0.name);mesh.receiveShadow=true}});return {root:gltf.scene,manifest:nextManifest}}
async function activateModel(key){const token=++loadToken;$('#loading').style.display='grid';$('#loadingText').textContent='กำลังเตรียมโมเดล';let loaded;if(key==='exterior'){const [base,floor1,floor2]=await Promise.all([readModel('upper'),readModel('floor1'),readModel('floor2')]);trimToUpper(base.root);base.root.position.y=-.3;floor1.root.position.set(-73.308125,.082155,-26.67429);floor2.root.position.set(-120.03719,3.232155,-28.609837);const root=new THREE.Group();root.add(base.root,floor1.root,floor2.root);loaded={root,manifest:base.manifest}}else loaded=await readModel(key);if(token!==loadToken){disposeModel(loaded.root);return}if(model){scene.remove(model);disposeModel(model)}model=loaded.root;manifest=loaded.manifest;currentModelKey=key;scene.add(model);model.updateMatrixWorld(true);modelBounds=new THREE.Box3().setFromObject(model);placeSun();$('#loading').style.display='none'}
window.__coco={upperPlane,THREE,scene,renderer,controls,sun,get camera(){return camera},get model(){return model},setMode,placeSun};activateModel('exterior').then(()=>setMode('exterior')).catch(err=>{$('#loading').style.display='none';$('#gpuFallback').hidden=false;status('เปิดโมเดลไม่สำเร็จ: '+err.message);console.error(err)});
let slowFrames=0,fastFrames=0;function adapt(ft){if(document.hidden||ft>400)return;if(ft>(mobile?48:34)){slowFrames++;fastFrames=0}else{fastFrames++;slowFrames=Math.max(0,slowFrames-1)}if(slowFrames>20&&pixelRatio>.75){pixelRatio=Math.max(.75,pixelRatio-.25);renderer.setPixelRatio(pixelRatio);slowFrames=0}else if(fastFrames>240&&pixelRatio<maxRatio){pixelRatio=Math.min(maxRatio,pixelRatio+.25);renderer.setPixelRatio(pixelRatio);fastFrames=0}}
function animate(now){requestAnimationFrame(animate);if(now-lastFrame<(mobile?1000/30:1000/45))return;const ft=now-lastFrame;lastFrame=now;adapt(ft);const dt=Math.min((now-last)/1000,.05);last=now;if(tour){const t=Math.min((now-tour.start)/7500,1),e=t*t*(3-2*t),a=e*Math.PI*.7;camera.position.set(tour.center.x+Math.cos(a)*1.25, tour.center.y,tour.center.z+Math.sin(a)*1.25);camera.lookAt(tour.center.x+Math.cos(a+.75)*2,tour.center.y,tour.center.z+Math.sin(a+.75)*2);if(t===1){tour=null;status('ทัวร์เร็วเสร็จแล้ว · เลือกห้องอื่นได้')}}if(['walk','tour'].includes(mode)&&!tour){const speed=2.1*dt,forward=new THREE.Vector3(-Math.sin(walkYaw),0,-Math.cos(walkYaw)),side=new THREE.Vector3(forward.z,0,-forward.x);if(keys.has('w')||keys.has('arrowup'))camera.position.addScaledVector(forward,speed);if(keys.has('s')||keys.has('arrowdown'))camera.position.addScaledVector(forward,-speed);if(keys.has('a')||keys.has('arrowleft'))camera.position.addScaledVector(side,-speed);if(keys.has('d')||keys.has('arrowright'))camera.position.addScaledVector(side,speed);const b=manifest?.structureBounds;if(b){camera.position.x=THREE.MathUtils.clamp(camera.position.x,b[0][0]-.5,b[1][0]+.5);camera.position.z=THREE.MathUtils.clamp(camera.position.z,b[0][2]-.5,b[1][2]+.5);camera.position.y=layerHeight(floor)+1.65}}if(mode==='iso'){controls.update();updateBubbles()}else if(mode==='exterior')controls.update();renderer.render(scene,camera)}requestAnimationFrame(animate);
