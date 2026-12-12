#!/usr/bin/env python3
# OwlBreak for Linux: entry point.
#   --test                     1-minute interval
#   --preview                  show a break right away (add --water for the water break)
#   --render-frames dir [lang] write sample frames as PNG and exit (CI checks the drawing)
#   --verify file sig          exit 0 if the file's signature matches the built-in public key
#   --in-call                  exit 0 if a call is going on (an app is recording from a microphone)
import os
import sys


def main():
    args = sys.argv[1:]
    if '--verify' in args:
        i = args.index('--verify')
        from support import verify
        try:
            with open(args[i + 1], 'rb') as f:
                data = f.read()
            with open(args[i + 2], encoding='ascii') as f:
                sig = f.read()
        except (OSError, IndexError, ValueError):
            sys.exit(2)
        sys.exit(0 if verify(data, sig) else 1)
    if '--in-call' in args:
        from support import in_call
        sys.exit(0 if in_call() else 1)
    if '--render-frames' in args:
        i = args.index('--render-frames')
        from scene import render_frames
        from water import render_frames as water_frames
        render_frames(args[i + 1], args[i + 2] if i + 2 < len(args) else None)
        water_frames(args[i + 1])
        return

    # On Wayland, windows can't place themselves or stay on top; XWayland lets the popup sit in the corner.
    if os.environ.get('DISPLAY') and 'GDK_BACKEND' not in os.environ:
        os.environ['GDK_BACKEND'] = 'x11'
    try:
        from app import App
    except (ImportError, ValueError) as e:
        sys.stderr.write('OwlBreak needs Python GTK 3 (python3-gi, gir1.2-gtk-3.0): %s\n' % e)
        sys.exit(1)
    App('--test' in args, '--preview' in args, '--updated' in args, '--water' in args).run([sys.argv[0]])


if __name__ == '__main__':
    main()
