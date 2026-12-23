#!/usr/bin/env python3
"""Runs the project in a small background window with a real GPU, executes a GDScript against it and prints what it returns.

  python3 tools/lab.py "only=dirt" "await lab.until('hit', 4); await lab.snap('dirt-hit')"
  python3 tools/lab.py "only=dirt size=2560x1440" "return await lab.bench(200)"
  python3 tools/lab.py "only=dirt" @world/dirt/test.gd            a file with  func run(lab):

First argument: options separated by spaces. only=a,b loads the real version of these modules and stand-ins for the others
(without it everything that exists is real), stub=a,b the other way round, off=gi,ssgi switches features off, size=WxH (default 1600x900),
view=5 debug picture, cam=close, headless (no GPU, for rules and data). The helpers are described at the top of lab/lab.gd.
macOS draws nothing for a window that is completely covered: keep the small test window visible, or the run waits until it times out.
Exit code 1 after script errors, engine errors, GPU errors or failed checks. A run with errors is a failed run, even if the picture looks fine."""
import atexit, fcntl, os, re, signal, subprocess, sys, threading

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
godot = os.environ.get('GODOT', os.path.join(root, '..', 'godot-engine', 'Godot.app', 'Contents', 'MacOS', 'Godot'))
opts = (sys.argv[1] if len(sys.argv) > 1 else '').split()
code = sys.argv[2] if len(sys.argv) > 2 else 'await lab.step(30)'
if not any(o.startswith('size=') for o in opts): opts.append('size=1600x900')
cmd = [godot, '--path', root]
if 'headless' in opts: opts.remove('headless'); cmd.append('--headless')
else: cmd += ['--position', '20,900', '--resolution', '320x180']
# Godot takes a changed model or picture only after an import. One runner at a time does it, the others wait.
os.makedirs(os.path.join(root, '.godot'), exist_ok=True); stamp = os.path.join(root, '.godot', 'lab-import'); lock = open(stamp + '.lock', 'w'); fcntl.flock(lock, fcntl.LOCK_EX)
newest = max([os.path.getmtime(os.path.join(d, f)) for d, s, fs in os.walk(os.path.join(root, 'fighters')) if '/source' not in d for f in fs if f.endswith(('.glb', '_mask.png'))] or [0])
if '--import' in sys.argv or not os.path.exists(stamp) or os.path.getmtime(stamp) < newest:
    subprocess.run([godot, '--headless', '--path', root, '--import'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=900)
    open(stamp, 'w').close(); os.utime(stamp, (newest, newest))
fcntl.flock(lock, fcntl.LOCK_UN)
script = 'script=res://' + code[1:] if code.startswith('@') else 'run=' + code
timeout = float(os.environ.get('LAB_TIMEOUT', 170))
# No window may outlive its test: clear orphans of earlier runners (parent gone, started by this script), and take ours down with us.
for l in subprocess.run(['ps', '-Ao', 'pid=,ppid=,command='], capture_output=True, text=True, errors='replace').stdout.splitlines():
    f = l.split(None, 2)
    if len(f) == 3 and f[1] == '1' and 'Contents/MacOS/Godot --path ' + root + ' ' in f[2] and ' limit=' in f[2]:
        try: os.kill(int(f[0]), signal.SIGTERM)
        except OSError: pass
opts.append('limit=%d' % (timeout + 15))
p = subprocess.Popen(cmd + ['--'] + opts + [script], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace')
got, killed = [], []
atexit.register(lambda: p.poll() is None and p.kill())
for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP): signal.signal(s, lambda *_: sys.exit(1))
def stop(why): killed.append(why); p.kill()
watch = threading.Timer(timeout, stop, ['TIMEOUT after %d s (LAB_TIMEOUT sets the limit)' % timeout]); watch.start()
broken = None
for line in p.stdout:
    got.append(line)
    # a script that does not parse, or an error during start-up, would leave the window waiting for ever
    if broken is None and re.search(r'Parse Error|Failed to load script|Failed to instantiate an autoload', line):
        broken = threading.Timer(4, stop, ['stopped: a script does not load']); broken.start()
p.wait(); watch.cancel()
if broken: broken.cancel()
out = ''.join(got) + '\n' + '\n'.join(killed)

skip = re.compile(r'^(Godot Engine v|Metal \d|LAB DONE|\s*$)|RIDs? of type|leaked|at: (_free|finalize|~|cleanup)|ObjectDB instances|resources still in use|Pages in use|At exit')
seen, bad, lines = {}, False, []
for line in out.splitlines():
    if skip.search(line): continue
    if re.search(r'^(SCRIPT ERROR|ERROR|USER ERROR|SHADER ERROR|GPU ERROR|CHECK FAILED|RUN FAILED|TIMEOUT)|Parse Error', line): bad = True
    seen[line] = seen.get(line, 0) + 1
    if seen[line] <= 2: lines.append(line)
print('\n'.join(lines[:400]))
rep = [(n, l) for l, n in seen.items() if n > 2 and 'at:' not in l]
if rep: print('\nrepeated: ' + '; '.join('%dx %s' % (n, l.strip()[:120]) for n, l in rep[:8]))
done = re.search(r'LAB DONE (\d+)', out)
if not done: print('RUN FAILED: the script never finished (exit code %s)' % p.returncode); bad = True
sys.exit(1 if bad or done and done.group(1) != '0' else 0)
