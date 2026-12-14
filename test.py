import os,pty,subprocess,select,tempfile
with tempfile.TemporaryDirectory() as d:
    subprocess.check_call(['swiftc','Link.swift','Test.swift','-o',d+'/test'])
    m,s=pty.openpty()
    p=subprocess.Popen([d+'/test',os.ttyname(s)])
    for cmd in 'ATZ ATE0 ATL0 ATH1 ATSP6 ATCAF1 ATCFC1 ATSH7E4 ATCRA7EC ATAT0 ATST0A ATFCSH7E4 ATFCSD300000 ATFCSM1 2101 2102 2103 2104 2105'.split():
        assert select.select([m],[],[],6)[0]
        assert os.read(m,100)==(cmd+'\r').encode()
        out='OK'
        if cmd.startswith('21'):
            i=int(cmd[-1])
            a=[0]*36
            if i==1:
                a[10:14]=[255,156,14,66]
                a[16]=253
            elif i==5:a[31]=150
            else:a[4:]=[190]*31+[191]
            b=bytes([97,i]+a)
            out='026\r'+'\r'.join(f'{j}:{b[k:k+n].hex(" ")}' for j,(k,n) in enumerate([(0,6)]+[(x,7) for x in range(6,38,7)]))
        os.write(m,(out+'\r>').encode())
    assert p.wait(timeout=5)==0
