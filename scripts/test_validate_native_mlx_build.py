import copy
import plistlib
import unittest
from validate_native_mlx_build import BASE_ID, BASE_PLIST, validate


class NativeMLXBuildMetadataTests(unittest.TestCase):
    def setUp(self):
        self.base = plistlib.loads(BASE_PLIST.read_bytes())
        self.primary = copy.deepcopy(self.base)
        self.primary.update(CFBundleIdentifier=BASE_ID, CFBundleExecutable="iGenticDiagnostics")
        self.preview = copy.deepcopy(self.primary)
        self.preview.update(CFBundleIdentifier=BASE_ID + ".mlxpreview", CFBundleDisplayName="iGentic MLX Preview")
        del self.preview["CFBundleURLTypes"]

    def test_correct_primary_and_preview(self):
        validate(self.base, self.primary, "primary")
        validate(self.base, self.preview, "preview")

    def test_swapped_identities_and_name_rejected(self):
        with self.assertRaisesRegex(ValueError, "identity_mismatch"):
            validate(self.base, self.preview, "primary")
        with self.assertRaisesRegex(ValueError, "identity_mismatch"):
            validate(self.base, self.primary, "preview")
        self.primary["CFBundleDisplayName"] = "Other"
        with self.assertRaisesRegex(ValueError, "identity_mismatch"):
            validate(self.base, self.primary, "primary")

    def test_primary_missing_or_changed_handoff_rejected(self):
        del self.primary["CFBundleURLTypes"]
        with self.assertRaisesRegex(ValueError, "handoff_mismatch"):
            validate(self.base, self.primary, "primary")
        self.primary["CFBundleURLTypes"] = copy.deepcopy(self.base["CFBundleURLTypes"])
        self.primary["CFBundleURLTypes"][0]["CFBundleURLSchemes"] = ["other"]
        with self.assertRaisesRegex(ValueError, "handoff_mismatch"):
            validate(self.base, self.primary, "primary")

    def test_preview_must_not_register_handoff(self):
        self.preview["CFBundleURLTypes"] = []
        with self.assertRaisesRegex(ValueError, "unexpected_preview_handoff"):
            validate(self.base, self.preview, "preview")

    def test_permission_metadata_cannot_change(self):
        for variant, data in [("primary", self.primary), ("preview", self.preview)]:
            for change in ("add", "remove", "modify"):
                with self.subTest(variant=variant, change=change):
                    built = copy.deepcopy(data)
                    if change == "add":
                        built["NSCameraUsageDescription"] = "synthetic"
                    elif change == "remove":
                        del built["NSMicrophoneUsageDescription"]
                    else:
                        built["NSMicrophoneUsageDescription"] = "changed"
                    with self.assertRaisesRegex(ValueError, "permission_metadata_mismatch"):
                        validate(self.base, built, variant)

    def test_non_dictionary_plist_is_rejected(self):
        for base, built in [(self.base, []), ([], self.primary)]:
            with self.assertRaisesRegex(ValueError, "invalid_plist_shape"):
                validate(base, built, "primary")

    def test_wrong_executable_and_variant_rejected(self):
        self.primary["CFBundleExecutable"] = "Other"
        with self.assertRaisesRegex(ValueError, "executable_metadata_mismatch"):
            validate(self.base, self.primary, "primary")
        with self.assertRaisesRegex(ValueError, "unsupported_variant"):
            validate(self.base, self.primary, "unknown")


if __name__ == "__main__":
    unittest.main()
