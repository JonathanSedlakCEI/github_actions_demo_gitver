import importlib.util
import unittest
from pathlib import Path


MODULE_PATH = (
    Path(__file__).parent.parent
    / ".github"
    / "scripts"
    / "resolve_package_version.py"
)
SPEC = importlib.util.spec_from_file_location("resolve_package_version", MODULE_PATH)
VERSIONING = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(VERSIONING)


class VersionForBuildTests(unittest.TestCase):
    def test_first_stable_release_uses_gitversion_baseline(self):
        self.assertEqual(
            VERSIONING.version_for_build("10.2.3", None, False),
            "10.2.3",
        )

    def test_plain_merged_change_increments_latest_stable_patch(self):
        self.assertEqual(
            VERSIONING.version_for_build("10.0.0", None, False, "10.0.0"),
            "10.0.1",
        )

    def test_plain_update_after_prerelease_increments_stable_patch(self):
        self.assertEqual(
            VERSIONING.version_for_build(
                "10.0.0",
                "10.0.1-prerelease-01",
                False,
                "10.0.1",
            ),
            "10.0.2",
        )

    def test_breaking_change_increments_minor_and_resets_patch(self):
        self.assertEqual(
            VERSIONING.version_for_build(
                "10.2.0",
                None,
                False,
                "10.0.5",
                is_breaking_change=True,
            ),
            "10.1.0",
        )

    def test_gitversion_increment_is_not_applied_twice(self):
        self.assertEqual(
            VERSIONING.version_for_build("10.0.1", None, False, "10.0.0"),
            "10.0.1",
        )

    def test_stable_rerun_reuses_this_pull_requests_version(self):
        self.assertEqual(
            VERSIONING.version_for_build("10.0.0", "10.0.1", False, "10.0.1"),
            "10.0.1",
        )

    def test_first_prerelease_uses_two_digit_counter(self):
        self.assertEqual(
            VERSIONING.version_for_build("10.2.3", None, True),
            "10.2.3-prerelease-01",
        )

    def test_first_prerelease_uses_latest_stable_package_version(self):
        self.assertEqual(
            VERSIONING.version_for_build(
                "10.0.0",
                None,
                True,
                latest_stable="10.0.1",
            ),
            "10.0.1-prerelease-01",
        )

    def test_existing_prerelease_increments_its_counter(self):
        self.assertEqual(
            VERSIONING.version_for_build(
                "10.2.3",
                None,
                True,
                latest_prerelease="10.2.3-prerelease-09",
            ),
            "10.2.3-prerelease-10",
        )

    def test_existing_stable_pr_version_starts_prerelease_on_same_version(self):
        self.assertEqual(
            VERSIONING.version_for_build("10.2.3", "10.2.3", True),
            "10.2.3-prerelease-01",
        )

    def test_prerelease_uses_gitversion_minor_when_no_stable_exists(self):
        self.assertEqual(
            VERSIONING.version_for_build("10.3.0", "10.2.3", True),
            "10.3.0-prerelease-01",
        )

    def test_latest_stable_ignores_prerelease_versions(self):
        self.assertEqual(
            VERSIONING.latest_stable_version(
                [
                    {"name": "10.0.1-prerelease-12"},
                    {"name": "10.0.0"},
                    {"name": "10.0.2"},
                ]
            ),
            "10.0.2",
        )

    def test_prerelease_mode_continues_across_untagged_merges_until_stable(self):
        history = [{"name": "10.0.1"}]
        latest_stable = "10.0.1"
        published = []

        ordinary_stable_mode = VERSIONING.prerelease_mode_for_build(
            starts_prerelease=False,
            ends_prerelease=False,
            latest_published=VERSIONING.latest_published_version(history),
        )
        ordinary_stable = VERSIONING.version_for_build(
            "10.0.0",
            None,
            ordinary_stable_mode,
            latest_stable=latest_stable,
        )
        self.assertFalse(ordinary_stable_mode)
        self.assertEqual(ordinary_stable, "10.0.2")
        published.append(ordinary_stable)
        history.insert(0, {"name": ordinary_stable})
        latest_stable = ordinary_stable

        starts_mode = VERSIONING.prerelease_mode_for_build(
            starts_prerelease=True,
            ends_prerelease=False,
            latest_published=VERSIONING.latest_published_version(history),
        )
        first = VERSIONING.version_for_build(
            "10.0.0", None, starts_mode, latest_stable=latest_stable
        )
        self.assertEqual(first, "10.0.2-prerelease-01")
        published.append(first)
        history.insert(0, {"name": first})

        for expected in ("10.0.2-prerelease-02", "10.0.2-prerelease-03"):
            continues_mode = VERSIONING.prerelease_mode_for_build(
                starts_prerelease=False,
                ends_prerelease=False,
                latest_published=VERSIONING.latest_published_version(history),
            )
            version = VERSIONING.version_for_build(
                "10.0.0",
                None,
                continues_mode,
                latest_stable=latest_stable,
                latest_prerelease=VERSIONING.latest_published_version(history),
            )
            self.assertTrue(continues_mode)
            self.assertEqual(version, expected)
            published.append(version)
            history.insert(0, {"name": version})

        stable_mode = VERSIONING.prerelease_mode_for_build(
            starts_prerelease=False,
            ends_prerelease=True,
            latest_published=VERSIONING.latest_published_version(history),
        )
        stable_release = VERSIONING.version_for_build(
            "10.0.0",
            None,
            stable_mode,
            latest_stable=latest_stable,
        )
        self.assertFalse(stable_mode)
        self.assertEqual(stable_release, "10.0.3")
        published.append(stable_release)
        history.insert(0, {"name": stable_release})

        later_stable_mode = VERSIONING.prerelease_mode_for_build(
            starts_prerelease=False,
            ends_prerelease=False,
            latest_published=VERSIONING.latest_published_version(history),
        )
        later_stable = VERSIONING.version_for_build(
            "10.0.0",
            None,
            later_stable_mode,
            latest_stable=stable_release,
        )
        self.assertFalse(later_stable_mode)
        self.assertEqual(later_stable, "10.0.4")
        published.append(later_stable)

        breaking_stable = VERSIONING.version_for_build(
            "10.0.0",
            None,
            later_stable_mode,
            latest_stable=later_stable,
            is_breaking_change=True,
        )
        self.assertEqual(breaking_stable, "10.1.0")
        published.append(breaking_stable)

        self.assertEqual(
            published,
            [
                "10.0.2",
                "10.0.2-prerelease-01",
                "10.0.2-prerelease-02",
                "10.0.2-prerelease-03",
                "10.0.3",
                "10.0.4",
                "10.1.0",
            ],
        )

    def test_stable_tag_takes_precedence_over_prerelease_tag(self):
        self.assertFalse(
            VERSIONING.prerelease_mode_for_build(
                starts_prerelease=True,
                ends_prerelease=True,
                latest_published="10.0.1-prerelease-02",
            )
        )

    def test_breaking_change_during_prerelease_mode_remains_prerelease(self):
        self.assertEqual(
            VERSIONING.version_for_build(
                "10.0.0",
                None,
                True,
                latest_stable="10.0.1",
                is_breaking_change=True,
                latest_prerelease="10.0.1-prerelease-03",
            ),
            "10.1.0-prerelease-01",
        )

    def test_prerelease_reuses_exact_latest_stable_version(self):
        self.assertEqual(
            VERSIONING.version_for_build(
                "10.0.8",
                None,
                True,
                latest_stable="10.0.1",
            ),
            "10.0.1-prerelease-01",
        )

    def test_framework_major_overrides_previous_major_stable(self):
        self.assertEqual(
            VERSIONING.version_for_build(
                "11.0.0",
                None,
                True,
                latest_stable="10.4.2",
            ),
            "11.0.0-prerelease-01",
        )


class AuthorizationSafeRedirectHandlerTests(unittest.TestCase):
    def setUp(self):
        self.handler = VERSIONING.AuthorizationSafeRedirectHandler()
        self.request = VERSIONING.urllib.request.Request(
            "https://nuget.pkg.github.com/owner/package.nupkg",
            headers={
                "Authorization": "Basic secret",
                "Accept": "application/octet-stream",
            },
        )

    def test_cross_origin_redirect_drops_authorization(self):
        redirected = self.handler.redirect_request(
            self.request,
            None,
            302,
            "Found",
            {},
            "https://packagesstorage.blob.core.windows.net/package.nupkg?sig=redacted",
        )

        self.assertNotIn("Authorization", redirected.headers)
        self.assertEqual(redirected.headers["Accept"], "application/octet-stream")

    def test_same_origin_redirect_keeps_authorization(self):
        redirected = self.handler.redirect_request(
            self.request,
            None,
            302,
            "Found",
            {},
            "https://nuget.pkg.github.com/owner/other.nupkg",
        )

        self.assertEqual(redirected.headers["Authorization"], "Basic secret")


if __name__ == "__main__":
    unittest.main()
