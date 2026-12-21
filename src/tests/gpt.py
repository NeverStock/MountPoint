import struct,uuid,zlib,pathlib,sys
f=pathlib.Path(sys.argv[1]); sz=f.stat().st_size//512; end=sz+4095
def uid(s=None):return (uuid.UUID(s) if s else uuid.uuid4()).bytes_le
def crc(x):return zlib.crc32(x)&0xffffffff
guid=uid()
entries=struct.pack('<16s16sQQQ72s',uid(sys.argv[3] if len(sys.argv)>3 else 'EBD0A0A2-B9E5-4433-87C0-68B6B72699C7'),uid(),2048,2048+sz-1,0,'Lab'.encode('utf-16-le')).ljust(128*128,b'\0')
def header(cur,other,table):
 d=struct.pack('<8sIIIIQQQQ16sQIII',b'EFI PART',0x10000,92,0,0,cur,other,34,end-33,guid,table,128,128,crc(entries))
 return (d[:16]+struct.pack('<I',crc(d))+d[20:]).ljust(512,b'\0')
with open(sys.argv[2],'xb') as dest:
 dest.write(b'\0'*446+struct.pack('<B3sB3sII',0,b'\0\2\0',238,b'\xff'*3,1,end)+b'\0'*48+b'\x55\xaa')
 dest.write(header(1,end,2));dest.write(entries)
 dest.seek(2048*512)
 with f.open('rb') as src:
  import shutil;shutil.copyfileobj(src,dest)
 dest.seek((end-32)*512);dest.write(entries);dest.write(header(end,1,end-32))
