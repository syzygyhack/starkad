import os, fcntl, select, struct, subprocess, sys

FD = os.open('/dev/hidraw0', os.O_RDWR | os.O_NONBLOCK)

def feature_get(report_id, length=32):
    buf = bytearray(length)
    buf[0] = report_id
    fcntl.ioctl(FD, 0xC0000000 | (length << 16) | (ord('H') << 8) | 0x07, buf)
    return bytes(buf)

def feature_set(payload):
    buf = bytearray(32)
    buf[:len(payload)] = payload
    fcntl.ioctl(FD, 0xC0000000 | (32 << 16) | (ord('H') << 8) | 0x06, buf)

print("serial raw:", feature_get(0x06))
print("firmware raw:", feature_get(0x05))

# brightness 40%
feature_set(bytes([0x03, 0x08, 40]))

subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i",
                "color=c=0x6C5CE7:s=72x72", "-frames:v", "1", "/tmp/key.jpg"], check=True)
img = open('/tmp/key.jpg','rb').read()
print("jpeg bytes:", len(img))

def send_image(key, img):
    page = 0
    sent = 0
    while sent < len(img):
        n = min(len(img) - sent, 1016)
        last = 1 if sent + n == len(img) else 0
        hdr = bytes([0x02, 0x07, key, last, n & 0xff, (n >> 8) & 0xff,
                     page & 0xff, (page >> 8) & 0xff])
        payload = hdr + img[sent:sent+n]
        payload += b'\x00' * (1024 - len(payload))
        r = os.write(FD, payload)
        print("  write", r, "page", page, "len", n)
        sent += n
        page += 1

send_image(0, img)
send_image(1, img)

# read any pending input reports
r, _, _ = select.select([FD], [], [], 1.0)
if r:
    data = os.read(FD, 64)
    print("input report:", len(data), data.hex())
else:
    print("no input report within 1s")
os.close(FD)
