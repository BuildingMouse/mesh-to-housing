import argparse
import json
from pathlib import Path

from ..meshes.loading import MeshLoader
from .mesh import MeshApproximator


def main():
    parser = argparse.ArgumentParser(description="Approximate a static mesh with a small set of polygonal parts.")
    parser.add_argument("mesh", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--max-edges", type=int, default=32)
    parser.add_argument("--max-parts", type=int, default=8)
    parser.add_argument("--max-vertices", type=int, default=16)
    parser.add_argument("--resolution", type=int, default=24)
    parser.add_argument("--min-gain", type=float, default=.015)
    args = parser.parse_args()
    if args.out.resolve() == args.mesh.resolve():
        parser.error("Output cannot replace the input mesh")
    approximator = MeshApproximator(max_edges=args.max_edges, max_parts=args.max_parts,
                                   max_vertices=args.max_vertices, resolution=args.resolution, min_gain=args.min_gain)
    result = approximator.approximate(MeshLoader.load(args.mesh))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    temporary = args.out.with_suffix(args.out.suffix + ".tmp")
    temporary.write_text(json.dumps({"version": approximator.version, **result}, indent=2) + "\n")
    temporary.replace(args.out)
    print(f"Wrote {args.out}: {len(result['parts'])} parts, {result['edgeCount']} edges")


if __name__ == "__main__":
    main()
