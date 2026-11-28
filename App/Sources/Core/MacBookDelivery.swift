// TBD. Copyright (C) 2026 Alexander Yang.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import Foundation

/// Delivers completed downloads from mini Portable Drive staging to `macbook:~/Downloads`
/// via ops's delivery mechanism, leaving temporary staging copies in place until MacBook
/// is reachable and deleting them locally once checksum-verified on MacBook.
enum MacBookDelivery {

    private static let python = URL(fileURLWithPath: "/usr/bin/python3")

    /// Flushes any previously queued pending deliveries if MacBook is now reachable.
    static func flushPending() async {
        guard AppConfig.isHeadlessServer else { return }
        let script = """
        import sys
        sys.path.insert(0, "/Users/Shared/Runtime/ops/install")
        from ops.context import Context
        from ops.registry import Registry
        from ops.commands import files
        ctx = Context(Registry())
        files.flush_pending(ctx, quiet=True, budget=120)
        """
        _ = try? await ProcessRunner.run(
            executable: python,
            arguments: ["-c", script],
            timeout: 180
        )
    }

    /// Delivers `fileURL` (or chapter split outputs) to `macbook:~/Downloads` via ops,
    /// removing the temporary mini Portable Drive file once verified on MacBook, or
    /// recording it as pending in `deliveries.jsonl` so ops scheduler flushes it later.
    static func deliver(fileURL: URL, isSplitChapters: Bool = false) async {
        guard AppConfig.isHeadlessServer else { return }
        var targets: [String] = []
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path) {
            targets.append(fileURL.path)
        }
        var chaptersDir: URL?
        if isSplitChapters {
            let dir = fileURL.deletingLastPathComponent()
                .appendingPathComponent(fileURL.deletingPathExtension().lastPathComponent + " (Chapters)", isDirectory: true)
            if let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) {
                chaptersDir = dir
                for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    let isFile = (try? child.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile ?? false
                    if isFile { targets.append(child.path) }
                }
            }
        }
        guard !targets.isEmpty else { return }

        let script = """
        import os, shutil, sys, time, uuid
        sys.path.insert(0, "/Users/Shared/Runtime/ops/install")
        from ops import ledger
        from ops.context import Context
        from ops.registry import Registry
        from ops.commands import files

        ctx = Context(Registry())
        files.flush_pending(ctx, quiet=True, budget=120)
        cleanup_dir = sys.argv[1]
        for src in sys.argv[2:]:
            if not os.path.isfile(src):
                continue
            name = os.path.basename(src)
            did = f"{time.strftime('%Y%m%d-%H%M%S')}-{uuid.uuid4().hex[:6]}"
            row = {
                "id": did,
                "at": files.now_iso(),
                "account": ctx.account,
                "caller": ctx.caller or "tbd",
                "src": src,
                "machine": "macbook",
                "dest_dir": "~/Downloads",
                "expires": None,
                "bytes": os.path.getsize(src),
                "name": name,
                "why": "tbd download",
            }
            try:
                ok, final = files._send(ctx, src, "macbook", "~/Downloads", None, name)
            except Exception as exc:
                ok, final = False, str(exc)
            if ok:
                files.append_jsonl(files.DELIVERIES, dict(row, status="delivered", dest=final))
                ledger.record(ctx, "deliver", id=did, src=src, dest=f"macbook:{final}", expires=None, why="tbd download")
                try:
                    os.remove(src)
                except OSError:
                    pass
            else:
                files.append_jsonl(files.DELIVERIES, dict(row, status="pending", file=src, why=final))
                ledger.record(ctx, "deliver-pending", id=did, src=src, staged=src, why=final)
        if cleanup_dir and os.path.isdir(cleanup_dir) and not os.listdir(cleanup_dir):
            try:
                os.rmdir(cleanup_dir)
            except OSError:
                pass
        """
        _ = try? await ProcessRunner.run(
            executable: python,
            arguments: ["-c", script, chaptersDir?.path ?? ""] + targets,
            timeout: 3600
        )
    }
}
