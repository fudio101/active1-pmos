# vendor-blobs/

Proprietary firmware for the Vsmart Active 1 that has no usable public source (not in
linux-firmware, or the copy there does not work).

> **Nura's `firmware-vsmart-zangyapro` package downloads `board-2.bin` from a fixed commit of
> this repo** (`_blobs_rev`, a raw GitHub URL). So the repo must stay public and keep its name,
> and **its history must never be rewritten**. Moving or changing the file in a new commit does
> not break the download.

The package recipe lives in Nura's pmaports, not here. The default branch is `master`.

## `board-2.bin`

| Property | Value |
|----------|-------|
| Purpose | ath10k WCN3990 board data (BDF) container: `QCA-ATH10K-BOARD` magic, `bus=snoc` qmi-board-id table |
| Size | 480048 bytes (25 entries, 18 unique BDFs, each 19152 bytes) |
| sha512 | `424d328ebc8cf56d2112f687ab4f175cdf97cb8eac37e9390b6aeee87c022c6b97b7ad29cb2a1b955a781df02a88cff900cd1495bbcda9029af86754289fefe4` |
| Board id of this phone | `qmi-board-id=ff` (dmesg: `qmi chip_id 0x140 ... board_id 0xff`) |
| Status | works: Wi-Fi connects and stays up (tested 2026-06 to 2026-10) |

**Origin: unknown.** It was first committed in `6ea2567` (2026-06-13) with no note on its
source. It does not come from the stock `/vendor/firmware/wlan/`: that folder only holds
`qca_cld/`, and no `board*.bin` is on any vendor, modem, dsp, bluetooth or persist partition.

**What it contains** (compared with a phone, 2026-10-10): the phone's own board files with a
small change. The modem partition (`modem_a/image/` and `modem_b/image/`, identical) has 25
files:

| Modem file | `board-2.bin` entry |
|------------|---------------------|
| `bdwlan.bin` | `bus=snoc,qmi-board-id=ff` (the one this phone loads) |
| `bdwlan.102` ... `bdwlan.109` | `qmi-board-id=102` ... `109` |
| `bdwlan.bXX` (b04, b07, b09, b0a, b0b, b0d, b0e, b0f, b14, b30-b37) | `qmi-board-id=XX` |

Same 25 ids, same size, same 18 unique files. But **every entry differs from its modem file in
byte 12** (`01` or `04` on the phone, `05` here) and in the 16-bit checksum at bytes 10-11; the
`ff` entry also differs in byte 15 (`03` vs `00`). What byte 12 means, and who changed it, is
not known.

It is **not** linux-firmware's `ath10k/WCN3990/hw1.0/board-2.bin`. That is another table (for
Pixel, Dragonboard and Lenovo boards) whose `ff` entry has other RF data; with it this phone had
modem watchdog crashes (June 2026, not tested again).

```sh
ath10k-bdencoder -i board-2.bin      # list the entries (qca-swiss-army-knife)
```

It could be rebuilt from the phone's own `bdwlan.*` files with
`ath10k-bdencoder -c board-2.json`, as `firmware-xiaomi-whyred` does. Not done: the result would
have the original byte 12 and would need a new Wi-Fi test.

## Needed by the phone, but not stored here

- **`firmware-5.bin`** (ath10k feature description): not a blob. The firmware package generates
  it with `ath10k-fwencoder`.
- **`a512_zap.mbn`** (Adreno 512 zap shader): the firmware package downloads it from a fixed
  commit of TheMuppets `proprietary_vendor_xiaomi_wayne-common` (file
  `proprietary/vendor/firmware/a512_zap.elf`). It is the same across SDM660 vendor images. The
  packaged copy wins over the one `msm-firmware-loader` finds on the vendor partition.
- **`wlanmdsp.mbn`** (Wi-Fi DSP firmware): comes from the phone's own modem partition through
  `msm-firmware-loader`. It matches the running version `WLAN.HL.1.0.1.c2-00590`, so
  `linux-firmware-ath10k` is not needed.
- **Adreno 530 microcode:** Alpine's `firmware-qcom-adreno-a530`, a dependency of
  `device-vsmart-zangyapro`.
