import sys
head=[(f,b) for f,b in zip(range(300,1900,90),['A','START','A','A']*20)]
loop={'1':['B','B','LEFT','A'],'2':['A','B','B','RIGHT','A']}[sys.argv[1]]
tail=[(f,loop[i%len(loop)]) for i,f in enumerate(range(1950,2500,70))]
fight=[f'missao+{60+i*24}:{["Y","Y","Y","X","X","A","Y","B"][i%8]}:5' for i in range(60)]
fight+=[f'missao+{400+i*200}:{["UP","RIGHT","LEFT","DOWN"][i%4]}:5' for i in range(6)]
# menus : comptés à partir de l'écran titre, pour marcher aussi en avance rapide (DMC3_FAST_UNTIL=missao)
more=[(f,loop[i%len(loop)]) for i,f in enumerate(range(2500,9000,70))]
start=[f'{f}:{["A","START"][i%2]}:6' for i,f in enumerate(range(300,3000,90))]
print(','.join(start+[f'Title+{f-600}:{b}:6' for f,b in head+tail+more if f>=600]+fight))
