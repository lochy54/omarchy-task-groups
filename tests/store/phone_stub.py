import os
import sys
print('{"relays": 2}', flush=True)
for line in sys.stdin:
    with open(os.environ["TG_PHONE"], "a") as f:
        f.write(line)
