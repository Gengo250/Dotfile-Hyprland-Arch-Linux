"""Exercise the updater with real local Git remotes and temporary Stow targets."""
from pathlib import Path
import fcntl
import os
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
UPSTREAM = "https://github.com/Gengo250/Dotfile-Hyprland-Arch-Linux.git"


def run(*args, cwd=None, check=True):
    result = subprocess.run(args, cwd=cwd, capture_output=True, text=True, timeout=30)
    if check and result.returncode:
        raise AssertionError(f"{args}:\n{result.stdout}\n{result.stderr}")
    return result


class UpdateTests(unittest.TestCase):
    def setUp(self):
        self.assertTrue((ROOT / "UPDATE.sh").is_file(), "Remote updater is not implemented")
        self.tmp = tempfile.TemporaryDirectory(prefix="dotfiles update test ")
        self.addCleanup(self.tmp.cleanup)
        base = Path(self.tmp.name)
        self.remote = base / "remote.git"
        self.publisher = base / "publisher"
        self.checkout = base / "installed clone"
        self.target = base / "target home"
        self.target.mkdir()
        run("git", "init", "--bare", "--initial-branch=main", str(self.remote))
        run("git", "init", "--initial-branch=main", str(self.publisher))
        self.configure(self.publisher)
        for rel in ["UPDATE.sh", "INSTALL.sh", ".stow-local-ignore", ".local/bin/dotfiles-update"]:
            dest = self.publisher / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / rel, dest)
        self.write(".config/demo/settings.conf", "version=one\n")
        self.write(".config/demo/local.conf", "local=original\n")
        self.write(".config/demo/retired.conf", "retire me\n")
        self.write("README.md", "fixture readme\n")
        self.write(".gitignore", "ignored-local.conf\n")
        self.write("tests/not-installed.txt", "test fixture\n")
        self.commit(self.publisher, "Initial version")
        run("git", "remote", "add", "origin", str(self.remote), cwd=self.publisher)
        run("git", "push", "-u", "origin", "main", cwd=self.publisher)
        run("git", "clone", str(self.remote), str(self.checkout))
        self.configure(self.checkout)
        run("git", "remote", "set-url", "origin", UPSTREAM, cwd=self.checkout)
        # Raw origin remains canonical; Git transport is redirected to a local bare repo.
        run("git", "config", f"url.file://{self.remote}.insteadOf", UPSTREAM, cwd=self.checkout)

    def configure(self, repo):
        for key, value in [("user.name", "Updater test"), ("user.email", "test@example.invalid"),
                           ("commit.gpgsign", "false"), ("core.hooksPath", "/dev/null")]:
            run("git", "config", key, value, cwd=repo)

    def write(self, rel, text):
        p = self.publisher / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)

    def commit(self, repo, message):
        run("git", "add", "-A", cwd=repo)
        run("git", "commit", "-m", message, cwd=repo)

    def publish(self):
        self.commit(self.publisher, "Remote update")
        run("git", "push", "origin", "main", cwd=self.publisher)

    def update(self, *args):
        return run("bash", str(self.checkout / "UPDATE.sh"), "--target", str(self.target),
                   *args, check=False)

    def head(self):
        return run("git", "rev-parse", "HEAD", cwd=self.checkout).stdout.strip()

    def test_check_fetches_without_updating_checkout_or_links(self):
        before = self.head()
        self.write(".config/demo/settings.conf", "version=two\n")
        self.publish()
        result = self.update("--check")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("1 commit", result.stdout)
        self.assertEqual(self.head(), before)
        self.assertEqual(list(self.target.iterdir()), [])

    def test_update_links_new_files_removes_retired_links_and_is_repeatable(self):
        self.assertEqual(self.update().returncode, 0)
        self.write(".config/demo/settings.conf", "version=two\n")
        self.write(".config/demo/new.conf", "new=true\n")
        (self.publisher / ".config/demo/retired.conf").unlink()
        self.publish()
        result = self.update()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.target / ".config/demo/settings.conf").read_text(), "version=two\n")
        self.assertTrue((self.target / ".config/demo/new.conf").is_symlink())
        self.assertFalse(os.path.lexists(self.target / ".config/demo/retired.conf"))
        self.assertEqual(self.update().returncode, 0)
        for rel in ["README.md", "INSTALL.sh", "UPDATE.sh", "tests"]:
            self.assertFalse(os.path.lexists(self.target / rel), rel)

    def test_non_overlapping_local_edits_are_preserved(self):
        local = self.checkout / ".config/demo/local.conf"
        local.write_text("local=mine\n")
        self.write(".config/demo/settings.conf", "version=two\n")
        self.publish()
        result = self.update()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(local.read_text(), "local=mine\n")
        self.assertEqual((self.target / ".config/demo/local.conf").read_text(), "local=mine\n")

    def test_overlapping_local_edits_stop_without_losing_data_or_advancing_head(self):
        before = self.head()
        run("git", "config", "merge.autoStash", "true", cwd=self.checkout)
        local = self.checkout / ".config/demo/settings.conf"
        local.write_text("version=personal\n")
        self.write(".config/demo/settings.conf", "version=remote\n")
        self.publish()
        self.assertNotEqual(self.update().returncode, 0)
        self.assertEqual(self.head(), before)
        self.assertEqual(local.read_text(), "version=personal\n")
        self.assertEqual(run("git", "stash", "list", cwd=self.checkout).stdout, "")

    def test_local_commit_divergence_stops_without_merging(self):
        self.write(".config/demo/settings.conf", "version=remote\n")
        self.publish()
        (self.checkout / "personal.txt").write_text("personal commit\n")
        self.commit(self.checkout, "Personal version")
        before = self.head()
        self.assertNotEqual(self.update().returncode, 0)
        self.assertEqual(self.head(), before)
        self.assertEqual((self.checkout / "personal.txt").read_text(), "personal commit\n")

    def test_staged_changes_are_preserved_and_not_committed(self):
        local = self.checkout / ".config/demo/local.conf"
        local.write_text("local=staged\n")
        run("git", "add", ".config/demo/local.conf", cwd=self.checkout)
        before = self.head()
        self.assertNotEqual(self.update().returncode, 0)
        self.assertEqual(self.head(), before)
        self.assertIn("local=staged", run("git", "show", ":.config/demo/local.conf",
                                          cwd=self.checkout).stdout)

    def test_wrong_remote_is_rejected_before_fetch(self):
        run("git", "remote", "set-url", "origin", "https://github.com/hayyaoe/zenities",
            cwd=self.checkout)
        result = self.update("--check")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("origin", result.stderr)
        self.assertEqual(list(self.target.iterdir()), [])

    def test_unavailable_remote_does_not_apply_update(self):
        self.remote.rename(self.remote.with_name("offline.git"))
        before = self.head()
        self.assertNotEqual(self.update().returncode, 0)
        self.assertEqual(self.head(), before)
        self.assertEqual(list(self.target.iterdir()), [])

    def test_stow_conflict_preserves_real_file_and_retry_repairs_links(self):
        self.assertEqual(self.update().returncode, 0)
        self.write(".config/demo/new.conf", "remote=new\n")
        self.publish()
        conflict = self.target / ".config/demo/new.conf"
        conflict.write_text("personal file\n")
        result = self.update()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(conflict.read_text(), "personal file\n")
        conflict.rename(conflict.with_name("personal.conf"))
        self.assertEqual(self.update().returncode, 0)
        self.assertTrue(conflict.is_symlink())

    def test_removed_remote_file_does_not_remove_personal_real_file(self):
        self.assertEqual(self.update().returncode, 0)
        target = self.target / ".config/demo/retired.conf"
        target.unlink()
        target.write_text("personal override\n")
        (self.publisher / ".config/demo/retired.conf").unlink()
        self.publish()
        result = self.update()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(target.read_text(), "personal override\n")

    def test_installed_command_and_installer_update_entrypoint(self):
        self.assertEqual(self.update().returncode, 0)
        entry = self.target / ".local/bin/dotfiles-update"
        result = run(str(entry), "--target", str(self.target), "--check", check=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        result = run("bash", str(self.checkout / "INSTALL.sh"), "--update", "--check",
                     "--target", str(self.target), check=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("0 commit", result.stdout)
        result = run("bash", str(self.checkout / "INSTALL.sh"), "--help", check=False)
        self.assertEqual(result.returncode, 0)

    def test_detached_head_and_nested_target_are_rejected(self):
        run("git", "checkout", "--detach", cwd=self.checkout)
        self.assertNotEqual(self.update("--check").returncode, 0)
        run("git", "checkout", "main", cwd=self.checkout)
        result = run("bash", str(self.checkout / "UPDATE.sh"), "--target", str(self.checkout),
                     check=False)
        self.assertNotEqual(result.returncode, 0)


    def test_legacy_folded_stow_installation_can_update(self):
        run("stow", "--dir", str(self.checkout.parent), "--target", str(self.target),
            self.checkout.name)
        self.assertTrue((self.target / ".config").is_symlink())
        self.write(".config/demo/new.conf", "new=true\n")
        self.publish()
        result = self.update()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.target / ".config/demo/new.conf").read_text(), "new=true\n")

    def test_untracked_file_collision_stops_without_overwriting(self):
        before = self.head()
        personal = self.checkout / ".config/demo/new.conf"
        personal.write_text("personal untracked\n")
        self.write(".config/demo/new.conf", "remote content\n")
        self.publish()
        self.assertNotEqual(self.update().returncode, 0)
        self.assertEqual(self.head(), before)
        self.assertEqual(personal.read_text(), "personal untracked\n")

    def test_concurrent_update_lock_prevents_second_application(self):
        with (self.checkout / ".git/dotfiles-update.lock").open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            result = self.update()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("andamento", result.stderr)
        self.assertEqual(list(self.target.iterdir()), [])

    def test_ignored_local_file_is_not_overwritten_by_remote(self):
        before = self.head()
        personal = self.checkout / ".config/demo/ignored-local.conf"
        personal.write_text("ignored personal data\n")
        self.write(".config/demo/ignored-local.conf", "remote content\n")
        run("git", "add", "-f", ".config/demo/ignored-local.conf", cwd=self.publisher)
        self.publish()
        self.assertNotEqual(self.update().returncode, 0)
        self.assertEqual(self.head(), before)
        self.assertEqual(personal.read_text(), "ignored personal data\n")

    def test_removing_entire_directory_retires_legacy_folded_link(self):
        self.write("retired-folder/file.conf", "legacy file\n")
        self.publish()
        self.assertEqual(self.update().returncode, 0)
        (self.target / "retired-folder/file.conf").unlink()
        (self.target / "retired-folder").rmdir()
        (self.target / "retired-folder").symlink_to(self.checkout / "retired-folder")
        (self.publisher / "retired-folder/file.conf").unlink()
        self.publish()
        result = self.update()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(os.path.lexists(self.target / "retired-folder"))


if __name__ == "__main__":
    unittest.main()
