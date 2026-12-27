"""Decode independent native ZBar symbols from test PNGs (no network)."""
import ctypes as c
import sys
from PIL import Image
lib=c.CDLL("libzbar.so.0")
def f(name,args,ret):
    obj=getattr(lib,name);obj.argtypes=args;obj.restype=ret;return obj
P=c.c_void_p
scanner_new=f("zbar_image_scanner_create",[],P)
scanner_destroy=f("zbar_image_scanner_destroy",[P],None)
image_new=f("zbar_image_create",[],P)
image_destroy=f("zbar_image_destroy",[P],None)
set_format=f("zbar_image_set_format",[P,c.c_ulong],None)
set_size=f("zbar_image_set_size",[P,c.c_uint,c.c_uint],None)
set_data=f("zbar_image_set_data",[P,P,c.c_ulong,P],None)
scan=f("zbar_scan_image",[P,P],c.c_int)
first=f("zbar_image_first_symbol",[P],P)
next_symbol=f("zbar_symbol_next",[P],P)
get_data=f("zbar_symbol_get_data",[P],P)
get_len=f("zbar_symbol_get_data_length",[P],c.c_uint)
get_type=f("zbar_symbol_get_type",[P],c.c_int)
get_name=f("zbar_get_symbol_name",[c.c_int],c.c_char_p)
def decode(path):
    grayscale=Image.open(path).convert("L")
    raw=grayscale.tobytes()
    buffer=c.create_string_buffer(raw)
    scanner=scanner_new(); image=image_new()
    try:
        set_format(image,int.from_bytes(b"Y800","little"))
        set_size(image,*grayscale.size)
        set_data(image,c.cast(buffer,P),len(raw),None)
        n=scan(scanner,image)
        if n<0: raise RuntimeError("decoder failed")
        result=[]
        symbol=first(image)
        while symbol:
            result.append((get_name(get_type(symbol)).decode(),c.string_at(get_data(symbol),get_len(symbol)).decode("utf-8")))
            symbol=next_symbol(symbol)
        return result
    finally:
        image_destroy(image);scanner_destroy(scanner)
if __name__=="__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: verify_virtual_symbols.py <tsc-virtual-codes.png>")
    symbols = decode(sys.argv[1])
    expected = {("QR-Code", "QR-TEST-2026"), ("CODE-128", "CODE-128-A")}
    if set(symbols) != expected:
        raise SystemExit(f"Unexpected decoded symbols: {symbols}")
    print("Independent ZBar decoder passed:", symbols)
