"""Puts a Fellow Stagg EKG Pro on Wi-Fi over Bluetooth, without the Fellow app.

The kettle's setup mode is ESP-IDF's wifi_provisioning (security 1, PoP
abcd1234); the integration's own ble_provisioning.py speaks it, put on
sys.path by ./_package.nix. --scan-only reads the kettle's info and Wi-Fi status
and sends nothing.
"""

import asyncio
import getpass
import sys

from bleak import BleakClient, BleakScanner

import ble_provisioning as prov

# The integration's manifest.json matches the kettle by these.
SERVICE_UUIDS = {
    "021a9004-0382-4aea-bff4-6b3f1c5adfb4",
    "7aebf330-6cb1-46e4-b23b-7cc2262c605e",
}
PREFIXES = ("Stagg", "EKG", "Fellow")


def is_kettle(device, adv):
    name = adv.local_name or device.name or ""
    uuids = {u.lower() for u in adv.service_uuids}
    return name.startswith(PREFIXES) or bool(SERVICE_UUIDS & uuids)


async def main():
    print("Scanning for the kettle (10s)...")
    found = await BleakScanner.discover(timeout=10, return_adv=True)
    kettles = [(d, a) for d, a in found.values() if is_kettle(d, a)]
    if not kettles:
        sys.exit("No kettle found. Is it plugged in, and the Fellow app closed?")
    device, adv = max(kettles, key=lambda k: k[1].rssi)
    print(f"Found {adv.local_name or device.name} at {device.address} (RSSI {adv.rssi})")

    async with BleakClient(device) as client:
        print(f"Kettle: {await prov.async_read_kettle_info(client)}")
        if "--scan-only" in sys.argv:
            session = await prov.async_open_session(client)
            print(f"Wi-Fi: {await prov.async_get_wifi_status(client, session)}")
            return

        ssid = input("Wi-Fi network (2.4 GHz): ").strip()
        password = getpass.getpass("Password: ")
        print("Sending it, waiting for the kettle to join...")
        status = await prov.async_provision_wifi(client, ssid, password)
        print(f"Joined. In Home Assistant, its URL: http://{status.ip}")


asyncio.run(main())
