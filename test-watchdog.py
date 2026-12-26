"""Exercise the exact watchdog loop using temporary fake power commands. Never touches pmset."""
from pathlib import Path
import tempfile, subprocess, time, os
with tempfile.TemporaryDirectory() as d:
 p=Path(d); state=p/'state'; battery=p/'battery'; log=p/'log'; token=p/'token'
 pm=p/'pmset'; io=p/'ioreg'; sleep=p/'sleep';
 pm.write_text(f'''#!/bin/sh
case "$1" in -g) printf "Now drawing from 'Battery Power'\\n -InternalBattery-0 %s%%; discharging\\n" "$(cat '{battery}')";; -a) printf '%s' "$3" >'{state}'; echo "$3" >>'{log}';; esac
''');io.write_text(f'''#!/bin/sh
if [ "$(cat '{state}')" = 1 ]; then echo '"SleepDisabled" = Yes'; else echo '"SleepDisabled" = No'; fi
''');sleep.write_text('#!/bin/sh\n/bin/sleep 0.05\n');
 for x in [pm,io,sleep]: x.chmod(0o700)
 source=Path(__file__).resolve().parent.joinpath('Sources', 'watchdog.sh').read_text().replace('/usr/bin/pmset',str(pm)).replace('/usr/sbin/ioreg',str(io)).replace('/bin/sleep',str(sleep));script=p/'watchdog';script.write_text(source)
 def wait_for(pred):
  end=time.monotonic()+3
  while time.monotonic()<end:
   if pred():return
   time.sleep(.025)
  raise AssertionError('timeout')
 def init(initial='0',charge='90'):
  state.write_text(initial);battery.write_text(charge);log.write_text('');token.touch()
 def run(deadline=10,owner=None):return subprocess.Popen(['/bin/sh',str(script),str(token),str(owner or os.getpid()),str(int(time.time()+deadline)),'30'])
 def finish(proc):proc.wait(timeout=4);assert state.read_text()=='0';assert log.read_text().split()==['1','0']
 init();proc=run();wait_for(lambda:state.read_text()=='1');token.unlink();finish(proc);print('PASS: user toggle restores sleep')
 init();proc=run();wait_for(lambda:state.read_text()=='1');battery.write_text('30');finish(proc);print('PASS: battery threshold restores sleep')
 init();proc=run(deadline=2);wait_for(lambda:state.read_text()=='1');finish(proc);print('PASS: deadline restores sleep')
 init();owner=subprocess.Popen(['/bin/sleep','30']);proc=run(owner=owner.pid);wait_for(lambda:state.read_text()=='1');owner.terminate();owner.wait();finish(proc);print('PASS: app exit restores sleep')
 init();proc=run();wait_for(lambda:state.read_text()=='1');proc.terminate();finish(proc);print('PASS: TERM trap restores sleep')
 init(initial='1');proc=run();proc.wait(timeout=4);assert state.read_text()=='1' and log.read_text()=='';print('PASS: existing external override is not modified')
 init(charge='30');proc=run();proc.wait(timeout=4);assert state.read_text()=='0' and log.read_text()=='';print('PASS: low battery refuses to start')
 # Simulate delayed publication of SleepDisabled in IOKit.
 original=io.read_text(); delayed=p/'delayed'; delayed.write_text('0')
 io.write_text(f"""#!/bin/sh
if [ "$(cat '{state}')" = 1 ]; then
  n=$(cat '{delayed}'); echo $((n+1)) >'{delayed}'
  if [ "$n" -lt 4 ]; then echo '"SleepDisabled" = No'; exit 0; fi
fi
"""+original.split('\n',1)[1])
 init();proc=run();wait_for(lambda:int(delayed.read_text())>=5);token.unlink();finish(proc);print('PASS: delayed IOKit publication')
 io.write_text(original)
 # Simulate pmset returning success but never actually applying the flag.
 io.write_text("""#!/bin/sh
echo '"SleepDisabled" = No'
""")
 init();proc=run();proc.wait(timeout=6);assert proc.returncode!=0 and state.read_text()=='0';assert log.read_text().split()==['1','0'];print('PASS: failed flag publication restores sleep')
