import subprocess
base=subprocess.run(['python3',__file__.replace('long.py','k.py'),'1'],capture_output=True,text=True).stdout.strip().split(',')
base=[x for x in base if 'missao' not in x]
o=['missao+60:RB:15000']
for i in range(520):
    t=60+i*28; o.append(f'missao+{t}:{["Y","Y","Y","Y","X","Y","Y","A"][i%8]}:5')
for i in range(14): o.append(f'missao+{300+i*1000}:{["RIGHT","LEFT","UP","RIGHT"][i%4]}:5')
for i in range(100): o.append(f'missao+{14700+i*70}:A:6')
print(','.join(base+o))
