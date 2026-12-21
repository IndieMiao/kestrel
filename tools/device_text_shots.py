"""KES-C-57 evidence tool: screenshots of the text-heavy screens on an Android device or emulator.

    python3 tools/device_text_shots.py <out dir> [--serial emulator-5600] [--apk <scratch apk>] [--game <project dir>]

Builds a scratch debug APK from a copy of game/ whose main scene is tests/c57_device.gd (the
level-up cards with the longest descriptions, the formation page with every lead and assist
description, the growth page), installs it on the device (ANDROID_SERIAL or --serial), starts it
and saves `adb exec-out screencap -p` as <out dir>/<screen>.png whenever the harness logs
"C57_DEVICE shot=<screen>". The scratch APK carries the tests, so it is never a release: it is
written under a temporary directory (or --apk) and uninstalled again at the end. Same machine
requirements as tools/export_android.py (Godot, its Android templates, SDK, JDK, debug key).
"""
import argparse,os,re,shutil,subprocess,sys,tempfile,time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import export_android as ea

HARNESS='res://tests/c57_device.gd'
PACKAGE='dev.kestrel.textshots'
SCENE='[gd_scene load_steps=2 format=3]\n\n[ext_resource type="Script" path="%s" id="1"]\n\n[node name="C57Device" type="Node"]\nscript = ExtResource("1")\n'%HARNESS

def scratch_project(dst,src=None):
    """Copy game/ (or src) to dst with the harness as main scene and tests/ kept in the Android preset."""
    shutil.copytree(src or ea.game,dst,ignore=shutil.ignore_patterns('.godot'))
    (dst/'tests'/'c57_device.tscn').write_text(SCENE,encoding='utf-8')
    proj=(dst/'project.godot').read_text(encoding='utf-8')
    proj=re.sub(r'^run/main_scene=.*$','run/main_scene="res://tests/c57_device.tscn"',proj,flags=re.M)
    (dst/'project.godot').write_text(proj,encoding='utf-8')
    presets=(dst/'export_presets.cfg').read_text(encoding='utf-8')
    presets=presets.replace('exclude_filter="tests/*, ','exclude_filter="')
    # Its own package name, so an installed debug build (and its save) on the device is left alone.
    presets=presets.replace('package/unique_name="dev.kestrel.debug"','package/unique_name="%s"'%PACKAGE)
    (dst/'export_presets.cfg').write_text(presets,encoding='utf-8')
    return dst

def adb(st,serial,*a,**kw):
    return subprocess.run([str(Path(st['sdk'])/'platform-tools'/'adb'),'-s',serial,*a],**kw)

def main(argv=None):
    ap=argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('out')
    ap.add_argument('--serial',default=os.environ.get('ANDROID_SERIAL',''))
    ap.add_argument('--sdk')
    ap.add_argument('--keystore')
    ap.add_argument('--apk',help='where to put the scratch APK (default: a temporary directory)')
    ap.add_argument('--game',help='Godot project to build from (default game/; e.g. an older checkout for "before" shots)')
    ap.add_argument('--timeout',type=float,default=120.0)
    args=ap.parse_args(argv)
    if not args.serial:
        sys.exit('no device: set ANDROID_SERIAL or pass --serial')
    st=ea.preflight(args)
    if st['missing']:
        sys.exit('missing: '+'; '.join(st['missing']))
    out=Path(args.out)
    out.mkdir(parents=True,exist_ok=True)
    pkg=PACKAGE
    with tempfile.TemporaryDirectory(prefix='kestrel-c57-') as w:
        w=Path(w)
        proj=scratch_project(w/'game',args.game)
        if args.game:
            shutil.copy(ea.game/'tests'/'c57_device.gd',proj/'tests'/'c57_device.gd')
        apk=Path(args.apk) if args.apk else w/'c57-device.apk'
        rep,problems=ea.export_apk(st,apk,proj)
        # The scratch APK carries tests/ on purpose; anything else the verifier reports is real.
        problems=[p for p in problems if 'test' not in p.lower() and '包名' not in p]
        if args.game:                      # the verifier compares with this checkout's game/
            problems=[p for p in problems if '与仓库不一致' not in p]
        if problems:
            sys.exit('scratch APK problems: '+'; '.join(problems))
        adb(st,args.serial,'install','-r',str(apk),check=True)
        adb(st,args.serial,'logcat','-c',check=True)
        adb(st,args.serial,'shell','monkey','-p',pkg,'-c','android.intent.category.LAUNCHER','1',check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        log=subprocess.Popen([str(Path(st['sdk'])/'platform-tools'/'adb'),'-s',args.serial,'logcat','-v','raw','-s','godot:*'],
                             stdout=subprocess.PIPE,encoding='utf-8',errors='replace')
        shots,deadline=[],time.time()+args.timeout
        glog=open(out/'godot.log','w',encoding='utf-8')     # the game's own log next to the shots
        try:
            for line in log.stdout:
                glog.write(line)
                m=re.search(r'C57_DEVICE shot=(\w+)',line)
                if m:
                    time.sleep(1.0)            # let the frame land
                    png=out/(m.group(1)+'.png')
                    png.write_bytes(adb(st,args.serial,'exec-out','screencap','-p',stdout=subprocess.PIPE,check=True).stdout)
                    shots.append(png.name)
                    print('shot',png,flush=True)
                if 'C57_DEVICE done' in line or time.time()>deadline:
                    break
        finally:
            log.kill()
            glog.close()
        model=adb(st,args.serial,'shell','getprop','ro.product.model',stdout=subprocess.PIPE,encoding='utf-8').stdout.strip()
        size=adb(st,args.serial,'shell','wm','size',stdout=subprocess.PIPE,encoding='utf-8').stdout.strip()
        dens=adb(st,args.serial,'shell','wm','density',stdout=subprocess.PIPE,encoding='utf-8').stdout.strip()
        adb(st,args.serial,'shell','am','force-stop',pkg)
        adb(st,args.serial,'uninstall',pkg,stdout=subprocess.DEVNULL)
    print('device %s (%s), %s, %s; %d shots in %s'%(args.serial,model,size,dens,len(shots),out))
    return 0 if shots else 1

if __name__=='__main__':
    sys.exit(main())
