import zipfile, os, shutil
from pathlib import Path
base=Path.home()/'workspace'
dist=base/'neophi-godot/dist'
pdf=(base/'manual/NeoPHIマニュアル.pdf').read_bytes()
NOTES=[
 '・v1.0.10: 複数行を貼ってEnterを長押しすると順に発言し、末尾の空行で止まるようにしました (長押しでフォーカス先のボタン等が連発する件も修正)。',
 '・v1.0.10: タスクバー / Dock の点滅を、窓が前面でない時はメイン/サブタブ・Botの発言も含め基本全部点滅する形にしました (NotFlashRegexp.ini の除外が最優先。FlashRegexp.ini 合致と SoundFile.ini の空ファイル名は前面でも点滅します)。',
]
# 見本 ini: 原稿は samples/Config/ (UTF-8)、配布 zip では
# SoundRegexp.ini 等と同じ Config/ 配下・CP932・CRLF で入れる。
SAMPLES={}
for fn in ('FlashRegexp.ini','NotFlashRegexp.ini'):
    text=(base/'neophi-godot/samples/Config'/fn).read_text(encoding='utf-8')
    SAMPLES['Config/'+fn]=text.replace('\r\n','\n').replace('\n','\r\n').encode('cp932')
SOUND_NOTE='・v1.0.10 (差し替え): 音声URL再生 (/*snd=URL*/ タグ) が .mid / .midi にも対応しました。個人の発言に含めたタグでも再生されます。SoundRegexp.ini の sound/s.e/職員1.wav のような指定も、sound/se/ 側に置いたファイルや設定フォルダ配下から探せるようにしました。'
def hajime(old, enc):
    text=old.decode(enc)
    if 'v1.0.10:' not in text:
        if not text.endswith('\n'): text+='\n'
        text+='\n'.join(NOTES)+'\n'
    if SOUND_NOTE not in text:
        if not text.endswith('\n'): text+='\n'
        text+=SOUND_NOTE+'\n'
    if enc=='cp932':
        return text.replace('\r\n','\n').replace('\n','\r\n').encode('cp932')
    return text.encode('utf-8')
jobs={
 'NeoPHI-Windows.zip': ('cp932', {'NeoPHI.exe': dist/'NeoPHI.exe','NeoPHI.pck': dist/'NeoPHI.pck'}),
 'NeoPHI-Linux.zip': ('cp932', {'NeoPHI': dist/'linux/NeoPHI','NeoPHI.pck': dist/'linux/NeoPHI.pck'}),
 'NeoPHI-macOS.zip': ('utf-8', {}),
}
for p in (dist/'NeoPHI.app').rglob('*'):
    if p.is_file():
        jobs['NeoPHI-macOS.zip'][1][str(p.relative_to(dist))]=p
for name,(enc,repl) in jobs.items():
    src=base/'your_files'/name
    tmp=dist/(name+'.new')
    zin=zipfile.ZipFile(src)
    with zipfile.ZipFile(tmp,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as zout:
        seen=set()
        for info in zin.infolist():
            if info.filename in repl:
                data=repl[info.filename].read_bytes(); seen.add(info.filename)
            elif info.filename in SAMPLES:
                data=SAMPLES[info.filename]; seen.add(info.filename)
            elif info.filename=='NeoPHIマニュアル.pdf':
                data=pdf
            elif info.filename=='はじめに.txt':
                data=hajime(zin.read(info.filename),enc)
            else:
                data=zin.read(info.filename)
            ni=zipfile.ZipInfo(info.filename, date_time=info.date_time)
            ni.compress_type=zipfile.ZIP_DEFLATED
            ni.external_attr=info.external_attr
            ni.create_system=info.create_system
            zout.writestr(ni,data)
        for fn,path in repl.items():
            if fn not in seen:
                ni=zipfile.ZipInfo(fn); ni.compress_type=zipfile.ZIP_DEFLATED
                ni.external_attr=((0o100755) if os.access(path,os.X_OK) else (0o100644))<<16
                ni.create_system=3; zout.writestr(ni,path.read_bytes())
        for fn,data in SAMPLES.items():
            if fn not in seen:
                ni=zipfile.ZipInfo(fn); ni.compress_type=zipfile.ZIP_DEFLATED
                ni.external_attr=(0o100644)<<16
                ni.create_system=3; zout.writestr(ni,data)
    zin.close(); shutil.move(str(tmp),str(src))
    z=zipfile.ZipFile(src)
    print(name,len(z.namelist()),src.stat().st_size)
    print(' bad',[n for n in z.namelist() if n.endswith(('phi.cd','phi.sav','phi.qst'))])
    print(' samples',[n for n in z.namelist() if 'FlashRegexp' in n])
    jp=[i for i in z.infolist() if any(ord(c)>127 for c in i.filename)]
    print(' jp',len(jp),'utf8',sum(1 for i in jp if i.flag_bits&0x800))
