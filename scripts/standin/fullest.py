"""Picks the whole shot from several takes of one stand-in scene.

Headless Chrome now and then leaves part of a page unpainted (transparent), and can
stay that way for several takes in a row, so two matching takes do not prove a
picture whole. A partly painted take always has fewer painted pixels than the whole
one: this prints the take with the most, and how many takes are byte for byte that
one. Usage: python fullest.py take1.png take2.png ...
"""
import sys

from PIL import Image


def painted(path):
    alpha = Image.open(path).convert("RGBA").getchannel("A")
    return sum(alpha.histogram()[1:])


def main(paths):
    best = max(paths, key=painted)
    data = open(best, "rb").read()
    same = sum(1 for p in paths if open(p, "rb").read() == data)
    print(same, best)


if __name__ == "__main__":
    main(sys.argv[1:])
