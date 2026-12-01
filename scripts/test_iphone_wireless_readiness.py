#!/usr/bin/env python3
"""Deterministic offline tests; no device, network or Apple account required."""
import json
import unittest

from iphone_wireless_readiness import coredevice_summary, mobilecli_summary, readiness, unique_object


def example_device(*, kind="iPhone", reality="physical", transport=None, tunnel="unavailable", paired=True):
    return {
        "hardwareProperties": {"platform": "iOS", "reality": reality, "deviceType": kind},
        "connectionProperties": {
            "transportType": transport,
            "tunnelState": tunnel,
            "pairingState": "paired" if paired else "unpaired",
        },
        "identifier": "PRIVATE-NOT-FOR-OUTPUT",
        "deviceProperties": {"name": "PRIVATE-NOT-FOR-OUTPUT"},
    }


class WirelessReadinessTests(unittest.TestCase):
    def test_known_but_unavailable_physical_iphone(self):
        result = coredevice_summary({"result": {"devices": [
            example_device(), example_device(reality="simulated", tunnel="connected")
        ]}})
        self.assertEqual(result, {
            "physical_wireless_tunnel_paired": False,
            "physical_wireless_iphone_count": 0,
            "physical_registered": True,
            "physical_paired": True,
            "physical_network_transport": False,
            "physical_tunnel_available": False,
        })
        self.assertFalse(readiness(result, {"mobilecli_real_discovered": False})[
            "wireless_discovery_candidate"
        ])

    def test_network_connected_device_still_not_proof_of_control(self):
        result = readiness(
            coredevice_summary({"result": {"devices": [
                example_device(transport="localNetwork", tunnel="connected")
            ]}}),
            mobilecli_summary({"status": "ok", "data": {"devices": [{"id": "PRIVATE"}]}}),
        )
        self.assertTrue(result["wireless_discovery_candidate"])
        self.assertFalse(result["wireless_screen_control_verified"])
        self.assertNotIn("PRIVATE", str(result))

    def test_multiple_devices_cannot_combine_separate_transport_and_tunnel(self):
        result = readiness(
            coredevice_summary({"result": {"devices": [
                example_device(transport="localNetwork", tunnel="unavailable"),
                example_device(transport="usb", tunnel="connected"),
            ]}}),
            {"mobilecli_real_discovered": True, "mobilecli_real_count": 1},
        )
        self.assertTrue(result["coredevice"]["physical_network_transport"])
        self.assertTrue(result["coredevice"]["physical_tunnel_available"])
        self.assertFalse(result["coredevice"]["physical_wireless_tunnel_paired"])
        self.assertFalse(result["wireless_discovery_candidate"])

    def test_unpaired_wireless_device_fails_closed(self):
        result = readiness(
            coredevice_summary({"result": {"devices": [
                example_device(
                    transport="localNetwork", tunnel="connected", paired=False
                ),
            ]}}),
            {"mobilecli_real_discovered": True, "mobilecli_real_count": 1},
        )
        self.assertFalse(result["wireless_discovery_candidate"])

    def test_usb_only_is_not_wireless_candidate(self):
        result = readiness(
            coredevice_summary({"result": {"devices": [
                example_device(transport="usb", tunnel="connected")
            ]}}),
            {"mobilecli_real_discovered": True, "mobilecli_real_count": 1},
        )
        self.assertFalse(result["wireless_discovery_candidate"])

    def test_ipad_and_unknown_device_type_are_not_iphones(self):
        for kind in ("iPad", None):
            with self.subTest(kind=kind):
                result = coredevice_summary({"result": {"devices": [
                    example_device(kind=kind, transport="localNetwork", tunnel="connected")
                ]}})
                self.assertFalse(result["physical_registered"])
                self.assertFalse(readiness(result, {"mobilecli_real_discovered": True,
                                                    "mobilecli_real_count": 1})["wireless_discovery_candidate"])

    def test_multiple_or_untyped_candidates_fail_closed(self):
        phone = example_device(transport="localNetwork", tunnel="connected")
        for count in (2, None, True):
            with self.subTest(count=count):
                result = coredevice_summary({"result": {"devices": [phone]}})
                self.assertFalse(readiness(result, {"mobilecli_real_discovered": True,
                                                    "mobilecli_real_count": count})["wireless_discovery_candidate"])
        result = coredevice_summary({"result": {"devices": [phone, phone]}})
        self.assertEqual(result["physical_wireless_iphone_count"], 2)
        self.assertFalse(readiness(result, {"mobilecli_real_discovered": True,
                                            "mobilecli_real_count": 1})["wireless_discovery_candidate"])

    def test_malformed_nested_coredevice_data_fails_closed(self):
        for value in (None, {"result": "bad"}, {"result": {"devices": "bad"}},
                      {"result": {"devices": ["bad"]}},
                      {"result": {"devices": [{"hardwareProperties": "bad"}]}}):
            with self.subTest(value=value):
                with self.assertRaises(ValueError):
                    coredevice_summary(value)

    def test_invalid_mobilecli_payload_fails_closed(self):
        with self.assertRaises(ValueError):
            mobilecli_summary({"status": "ok", "data": {"devices": "private"}})

    def test_explicit_unsuccessful_envelope_rejects_ready_looking_phone(self):
        payload = {"result": {"devices": [example_device(transport="localNetwork", tunnel="connected")]}}
        for info in (None, {}, {"outcome": "failure"}):
            with self.subTest(info=info), self.assertRaises(ValueError):
                coredevice_summary({**payload, "info": info})
        self.assertTrue(coredevice_summary({**payload, "info": {"outcome": "success"}})[
            "physical_wireless_tunnel_paired"])

    def test_duplicate_discovery_fields_rejected_without_value(self):
        with self.assertRaisesRegex(ValueError, "^duplicate discovery JSON field$"):
            json.loads('{"status":"PRIVATE","status":"ok"}', object_pairs_hook=unique_object)

    def test_empty_result_fails_closed(self):
        self.assertFalse(coredevice_summary({})["physical_registered"])
        self.assertFalse(mobilecli_summary({"status": "ok", "data": {"devices": []}})[
            "mobilecli_real_discovered"
        ])


if __name__ == "__main__":
    unittest.main()
