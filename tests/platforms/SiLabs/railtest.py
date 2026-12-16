import re
import sys

import test_lib

# Renode can exit the process without flushing buffered stdout when output is redirected to a file.
# Flush each line so the log captures the whole run, including the last steps.
sys.stdout.reconfigure(line_buffering=True)

################################################
# Globals
################################################

QUANTUM_TIME = 0.000020
TESTER_TIMEOUT = 1
PROMPT = ">"
DEBUG = True

################################################
# Utility functions
################################################

def send_packet(tx_node, rx_node, expect_rx):
    test_lib.write_line(tx_node, "tx 1")
    if expect_rx:
        test_lib.wait_for(rx_node, "\\(rxPacket\\)", endline=True)
        test_lib.wait_for(tx_node, "\\(txEnd\\)", endline=True)
    else:
        test_lib.wait_for(tx_node, "\\(txEnd\\)", endline=True)
        test_lib.assert_not_received(rx_node, "\\(rxPacket\\)")

def enable_rx(node, enable):
    test_lib.write_line(node, f"rx {1 if enable else 0}")
    if enable:
        test_lib.wait_for(node, "\\{Rx:Enabled\\}\\{Idle:Disabled\\}", endline=True)
    else:
        test_lib.wait_for(node, "\\{Rx:Disabled\\}\\{Idle:Enabled\\}", endline=True)

def set_channel(node, channel):
    test_lib.write_line(node, f"setChannel {channel}")
    test_lib.wait_for(node, f"\\{{channel:{channel}\\}}", endline=True)

def check_radio_state(node, state):
    test_lib.write_line(node, "getRadioState")
    test_lib.wait_for(node, f"radioState:{state}", endline=True)

def configure_802154_mode(node):
    test_lib.write_line(node, "enable802154 rx 100 192 864")
    test_lib.wait_for(node, "\\{idleTiming:100\\}\\{turnaroundTime:192\\}\\{ackTimeout:864\\}")
    test_lib.write_line(node, "config2p4GHz802154")
    test_lib.wait_for(node, "\\{802.15.4:Enabled\\}")
    test_lib.write_line(node, "acceptFrames 1 1 1 1")
    test_lib.wait_for(node, "\\{CommandFrame:Enabled\\}\\{AckFrame:Enabled\\}\\{DataFrame:Enabled\\}\\{BeaconFrame:Enabled\\}")
    test_lib.write_line(node, "setPromiscuousMode 0")
    test_lib.wait_for(node, "\\{PromiscuousMode:Disabled\\}")

def transmit(tx_node, rx_node, channel, expect, attempts=1, rx_len=None, antenna=None):
    if rx_len is None:
        pattern = f"\\(rxPacket\\).*\\{{channel:{channel}\\}}"
    else:
        pattern = f"\\(rxPacket\\)\\}}\\{{len:{rx_len}\\}}.*\\{{channel:{channel}\\}}"
    # The antenna field is printed before the channel field of an rxPacket.
    if antenna is not None:
        pattern = f"\\(rxPacket\\).*\\{{antenna:{antenna}\\}}.*\\{{channel:{channel}\\}}"
    # An expected reception is retried after a miss and passes on the first reception. Use one attempt, a
    # reception that needs a retry is a failure to investigate. An unexpected reception must not happen on
    # any of the attempts.
    for attempt in range(attempts):
        test_lib.write_line(tx_node, "tx 1")
        tx_line = test_lib.wait_for(tx_node, "\\(txEnd\\)", endline=True)
        duration_us = int(re.search(r"\{durationUs:(\d+)\}", tx_line).group(1))
        if not expect:
            # The packet is already over by txEnd. A short window is enough to prove it was not printed.
            test_lib.assert_not_received(rx_node, "\\(rxPacket\\)", timeout=0.002)
            continue
        try:
            test_lib.wait_for(rx_node, pattern, timeout=0.05, endline=True)
            return duration_us
        except RuntimeError:
            if attempt + 1 == attempts:
                raise
    return None

# First entry present in the image is used. The 250 kbps PHY is preferred.
# The high-rate PHYs use dual sync on the receiver. The 2 Mbps PHY uses the default transmitter PHY.
FCS_PHYS = (
    ("IEEE802154_2P4_MODE_FAST_CHANNEL_SWITCHING", None, "0x400"),
    ("IEEE802154_2P4_MODE_FCS_2MBPS", None, "0x404"),
    ("IEEE802154_2P4_MODE_FCS_1MBPS_FEC", "IEEE802154_2P4_MODE_1MBPS_FEC", "0x404"),
)
def fast_channel_switching_phy(node):
    test_lib.write_line(node, "list2p4Ghz802154Configs")
    line = test_lib.wait_for(node, r"\(list2p4Ghz802154Configs\)", endline=True)
    for name, tx_name, options in FCS_PHYS:
        match = re.search(r"\{(\d+):" + name + r"\}", line)
        if match is None:
            continue
        tx_phy = None
        if tx_name is not None:
            tx_match = re.search(r"\{(\d+):" + tx_name + r"\}", line)
            if tx_match is None:
                continue
            tx_phy = tx_match.group(1)
        return match.group(1), tx_phy, options
    test_lib.fail(f"No fast channel switching PHY was listed: {line}")

def find_phy_id(line, name):
    match = re.search(r"\{(\d+):" + name + r"\}", line)
    return None if match is None else match.group(1)

def prepare_channel_switching_nodes(rx_node, tx_node, rx_phy, tx_phy, rx_options):
    enable_rx(rx_node, False)
    enable_rx(tx_node, False)

    test_lib.write_line(rx_node, f"config2p4GHz802154 {rx_phy}")
    test_lib.wait_for(rx_node, "\\{802.15.4:Enabled\\}")
    test_lib.write_line(tx_node, "config2p4GHz802154" if tx_phy is None else f"config2p4GHz802154 {tx_phy}")
    test_lib.wait_for(tx_node, "\\{802.15.4:Enabled\\}")
    test_lib.write_line(tx_node, "settxdelay 1")
    test_lib.wait_for(tx_node, r"\(settxdelay\)")

    for node in (rx_node, tx_node):
        test_lib.write_line(node, "enable802154 rx 100 192 864")
        test_lib.wait_for(node, "\\{idleTiming:100\\}\\{turnaroundTime:192\\}\\{ackTimeout:864\\}")
        test_lib.write_line(node, "acceptFrames 1 1 1 1")
        test_lib.wait_for(node, "\\{DataFrame:Enabled\\}")
        test_lib.write_line(node, "setNotifications 1")
        test_lib.wait_for(node, "\\(setNotifications\\)")

    test_lib.write_line(rx_node, "setPromiscuousMode 1")
    test_lib.wait_for(rx_node, "\\{PromiscuousMode:Enabled\\}")
    test_lib.write_line(rx_node, f"setRxOptions {rx_options}")
    test_lib.wait_for(rx_node, "\\(setRxOptions\\)")

def test_series3_rx_channel_switching(rx_node, tx_node):
    phy, tx_phy, rx_options = fast_channel_switching_phy(rx_node)
    prepare_channel_switching_nodes(rx_node, tx_node, phy, tx_phy, rx_options)
    test_lib.write_line(rx_node, "configRxChannelSwitching802154 13 24")
    test_lib.wait_for(rx_node, "\\{Success:True\\}")

    # The pair above only sets which channels the RX may hop between. It does not set the start channel.
    # Start the RX on 13, one of the pair. The PHY config in prepare_channel_switching_nodes left it on 11.
    set_channel(rx_node, 13)
    enable_rx(rx_node, True)
    set_channel(tx_node, 13)
    transmit(tx_node, rx_node, 13, True)
    set_channel(tx_node, 24)
    transmit(tx_node, rx_node, 24, True)
    set_channel(tx_node, 20)
    transmit(tx_node, rx_node, 20, False, attempts=6)

    enable_rx(rx_node, False)
    test_lib.write_line(rx_node, "configRxChannelSwitching802154 11 25")
    test_lib.wait_for(rx_node, "\\{Success:True\\}")
    set_channel(rx_node, 25)
    enable_rx(rx_node, True)
    set_channel(tx_node, 11)
    transmit(tx_node, rx_node, 11, True)
    set_channel(tx_node, 25)
    transmit(tx_node, rx_node, 25, True)

    # The option is applied on the next RX entry.
    enable_rx(rx_node, False)
    test_lib.write_line(rx_node, "setRxOptions 0")
    test_lib.wait_for(rx_node, "\\(setRxOptions\\)")
    enable_rx(rx_node, True)
    set_channel(tx_node, 25)
    transmit(tx_node, rx_node, 25, True)
    set_channel(tx_node, 11)
    transmit(tx_node, rx_node, 11, False, attempts=6)

    enable_rx(rx_node, False)
    test_lib.write_line(rx_node, f"setRxOptions {rx_options}")
    test_lib.wait_for(rx_node, "\\(setRxOptions\\)")
    enable_rx(rx_node, True)
    transmit(tx_node, rx_node, 11, True)
    set_channel(tx_node, 25)
    transmit(tx_node, rx_node, 25, True)

    enable_rx(rx_node, False)
    test_lib.write_line(rx_node, "configRxChannelSwitching802154 11 25 1")
    test_lib.wait_for(rx_node, "\\{Success:True\\}")
    set_channel(rx_node, 11)
    enable_rx(rx_node, True)
    set_channel(tx_node, 25)
    transmit(tx_node, rx_node, 25, False, attempts=6)
    set_channel(tx_node, 11)
    transmit(tx_node, rx_node, 11, True)

def test_rx_2mbps_phy(rx_node, tx_node):
    # Plain 2 Mbps HDR PHY on channels 27 and 42, without channel switching. HDR frames use a 2-byte PHR,
    # so both nodes set it, and the transmitter sends a 20-byte frame as the salina HDR tests do.
    test_lib.write_line(rx_node, "list2p4Ghz802154Configs")
    line = test_lib.wait_for(rx_node, r"\(list2p4Ghz802154Configs\)", endline=True)
    phy = find_phy_id(line, "IEEE802154_2P4_MODE_2MBPS")
    if phy is None:
        test_lib.fail(f"No 2 Mbps PHY was listed: {line}")
    prepare_channel_switching_nodes(rx_node, tx_node, phy, phy, "0")
    # set802154PHR computes the PHR length from txDataLen when it runs, so the TX length must be set first.
    test_lib.write_line(tx_node, "setTxLength 20")
    test_lib.wait_for(tx_node, "\\(setTxLength\\)")
    for node in (rx_node, tx_node):
        test_lib.write_line(node, "set802154PHR 1 0 0")
        test_lib.wait_for(node, "\\(set802154PHR\\)")

    for channel in (27, 42):
        set_channel(rx_node, channel)
        enable_rx(rx_node, True)
        set_channel(tx_node, channel)
        transmit(tx_node, rx_node, channel, True, rx_len=20)
        enable_rx(rx_node, False)
    restore_250kbps_phr(tx_node)

# The 2-byte PHR stays in the TX buffer across PHY changes. Read with the 1-byte PHR of the 250 kbps PHY,
# it is an invalid frame length, which aborts every following TX.
def restore_250kbps_phr(tx_node):
    test_lib.write_line(tx_node, "set802154PHR 0")
    test_lib.wait_for(tx_node, "\\(set802154PHR\\)")

# Mode switch from the 250 kbps base PHY to the 2 Mbps PHY. Both nodes use the 2 Mbps PHY. Channels 11-26 are
# 250 kbps with dual sync, channels 27-42 are 2 Mbps on the frequency of (channel - 16). The RX sits on a base
# channel, listens for both sync words and is told which base channel may mode switch. The TX first sends a
# 250 kbps mode switch frame on that channel with the second sync word (SYNC1), then a 2 Mbps frame on that
# channel + 16, which is the same frequency. A 2 Mbps frame alone is not decoded by the 250 kbps RX. After the
# mode switch the RX receives the 20-byte 2 Mbps frame, then returns to 250 kbps when its timeout expires.
# Both options are bit 2: SL_RAIL_RX_OPTION_ENABLE_DUAL_SYNC and SL_RAIL_TX_OPTION_SYNC_WORD_ID.
MODE_SWITCH_BASE_CHANNEL = 24
MODE_SWITCH_HIGH_SPEED_OFFSET = 16
MODE_SWITCH_RX_TIMEOUT_US = 100000
DUAL_SYNC_RX_OPTION = "4"
SYNC1_TX_OPTION = "4"

def tx_mode_switch_frame(tx_node):
    set_channel(tx_node, MODE_SWITCH_BASE_CHANNEL)
    test_lib.write_line(tx_node, f"configTxOptions {SYNC1_TX_OPTION}")
    test_lib.wait_for(tx_node, "\\(configTxOptions\\)", endline=True)
    # PHR format 0 is the 1-byte PHR of the 250 kbps PHY.
    test_lib.write_line(tx_node, "set802154PHR 0")
    test_lib.wait_for(tx_node, "\\(set802154PHR\\)")
    test_lib.write_line(tx_node, "tx 1")
    test_lib.wait_for(tx_node, "\\(txEnd\\)", endline=True)

def tx_high_speed_frame(tx_node):
    test_lib.write_line(tx_node, "configTxOptions 0")
    test_lib.wait_for(tx_node, "\\(configTxOptions\\)", endline=True)
    # PHR format 1 is the 2-byte PHR of the 2 Mbps PHY.
    test_lib.write_line(tx_node, "set802154PHR 1 0 0")
    test_lib.wait_for(tx_node, "\\(set802154PHR\\)")
    set_channel(tx_node, MODE_SWITCH_BASE_CHANNEL + MODE_SWITCH_HIGH_SPEED_OFFSET)
    test_lib.write_line(tx_node, "tx 1")
    test_lib.wait_for(tx_node, "\\(txEnd\\)", endline=True)

def test_rx_mode_switch(rx_node, tx_node):
    test_lib.write_line(rx_node, "list2p4Ghz802154Configs")
    line = test_lib.wait_for(rx_node, r"\(list2p4Ghz802154Configs\)", endline=True)
    phy = find_phy_id(line, "IEEE802154_2P4_MODE_2MBPS")
    if phy is None:
        test_lib.fail(f"Mode switch needs the 2 Mbps PHY listed: {line}")
    prepare_channel_switching_nodes(rx_node, tx_node, phy, phy, DUAL_SYNC_RX_OPTION)
    # set802154PHR computes the PHR length from txDataLen when it runs, so the TX length must be set first.
    test_lib.write_line(tx_node, "setTxLength 20")
    test_lib.wait_for(tx_node, "\\(setTxLength\\)")

    # The CLI steps between the two frames take tens of milliseconds of emulated time, so the default 2 Mbps
    # timeout would expire before the second frame is sent.
    test_lib.write_line(rx_node, f"config2Mbps802154RxTimeout {MODE_SWITCH_RX_TIMEOUT_US}")
    test_lib.wait_for(rx_node, f"\\{{2MbpsRxTimeout:{MODE_SWITCH_RX_TIMEOUT_US}\\}}", endline=True)
    set_channel(rx_node, MODE_SWITCH_BASE_CHANNEL)
    test_lib.write_line(rx_node, f"config2Mbps802154RxChannel {MODE_SWITCH_BASE_CHANNEL}")
    test_lib.wait_for(rx_node, f"\\{{2MbpsRxChannel:{MODE_SWITCH_BASE_CHANNEL}\\}}", endline=True)
    enable_rx(rx_node, True)

    high_speed_channel = MODE_SWITCH_BASE_CHANNEL + MODE_SWITCH_HIGH_SPEED_OFFSET
    rx_pattern = f"\\(rxPacket\\)\\}}\\{{len:20\\}}.*\\{{channel:{high_speed_channel}\\}}"

    # Without a mode switch the 250 kbps RX does not decode the 2 Mbps frame.
    tx_high_speed_frame(tx_node)
    test_lib.assert_not_received(rx_node, "\\(rxPacket\\)", timeout=0.05)

    # Mode switch frame then 2 Mbps frame: the 2 Mbps frame is received. The mode switch frame itself does not
    # produce an rxPacket. Two rounds show the RX is armed again after each switch back.
    for _ in range(2):
        tx_mode_switch_frame(tx_node)
        test_lib.assert_not_received(rx_node, "\\(rxPacket\\)", timeout=0.002)
        tx_high_speed_frame(tx_node)
        test_lib.wait_for(rx_node, rx_pattern, timeout=0.2, endline=True)
        # Wait past the RX timeout: the RX is back on 250 kbps and ignores a 2 Mbps frame again.
        test_lib.assert_not_received(rx_node, "\\(rxPacket\\)", timeout=MODE_SWITCH_RX_TIMEOUT_US / 1e6 * 1.5)
        tx_high_speed_frame(tx_node)
        test_lib.assert_not_received(rx_node, "\\(rxPacket\\)", timeout=0.05)
    enable_rx(rx_node, False)
    restore_250kbps_phr(tx_node)

# CHANNEL_SWITCHING (bit 10) | ENABLE_DUAL_SYNC (bit 2)
SERIES2_FCS_RX_OPTIONS = "0x404"
SERIES2_SYNC_WORDS = "configSyncWords 8 167 47"
SERIES2_CHANNEL_PAIR = (16, 17)
SERIES2_BAND_EDGES = (11, 26)
SERIES2_OFF_PAIR_CHANNEL = 20

def configure_rx_channel_pair(node, first, second):
    test_lib.write_line(node, f"configRxChannelSwitching802154 {first} {second}")
    test_lib.wait_for(node, "\\{Success:True\\}")

def test_series2_rx_channel_switching(rx_node, tx_node):
    # Adapts Salina test_802154_rxChannelSwitching: one packet per step and single attempts.
    # The RX hops between the pair. The first channel of the pair is received on antenna 1 and the second on
    # antenna 0. ANT0 falls on the first channel, which selects antenna 1.
    test_lib.write_line(rx_node, "list2p4Ghz802154Configs")
    line = test_lib.wait_for(rx_node, r"\(list2p4Ghz802154Configs\)", endline=True)
    phy = find_phy_id(line, "IEEE802154_2P4_MODE_FAST_CHANNEL_SWITCHING")
    if phy is None:
        test_lib.fail(f"IEEE802154_2P4_MODE_FAST_CHANNEL_SWITCHING is not listed in this image: {line}")
    prepare_channel_switching_nodes(rx_node, tx_node, phy, phy, SERIES2_FCS_RX_OPTIONS)
    for node in (rx_node, tx_node):
        test_lib.write_line(node, SERIES2_SYNC_WORDS)
        test_lib.wait_for(node, "\\{Result:Success\\}")

    first, second = SERIES2_CHANNEL_PAIR
    enable_rx(rx_node, False)
    configure_rx_channel_pair(rx_node, first, second)
    set_channel(rx_node, first)
    enable_rx(rx_node, True)

    # Sync word 0, alternating through the pair. The antenna follows the channel.
    for _ in range(2):
        for channel, antenna in ((first, 1), (second, 0)):
            set_channel(tx_node, channel)
            transmit(tx_node, rx_node, channel, True, antenna=antenna)

    # Sync word 1 on the transmitter
    test_lib.write_line(tx_node, f"configTxOptions {SYNC1_TX_OPTION}")
    test_lib.wait_for(tx_node, "\\(configTxOptions\\)", endline=True)
    for _ in range(2):
        for channel, antenna in ((first, 1), (second, 0)):
            set_channel(tx_node, channel)
            transmit(tx_node, rx_node, channel, True, antenna=antenna)

    # A channel outside the pair is not received
    set_channel(tx_node, SERIES2_OFF_PAIR_CHANNEL)
    transmit(tx_node, rx_node, SERIES2_OFF_PAIR_CHANNEL, False, attempts=6)

    # RX on a channel outside the pair does not hop: that channel is received and the pair is not.
    # The antenna does not follow the channel there, so it is not checked.
    enable_rx(rx_node, False)
    set_channel(rx_node, SERIES2_OFF_PAIR_CHANNEL)
    enable_rx(rx_node, True)
    transmit(tx_node, rx_node, SERIES2_OFF_PAIR_CHANNEL, True)
    set_channel(tx_node, second)
    transmit(tx_node, rx_node, second, False, attempts=6)

    # Back on a pair channel the hop resumes, both channels are received again
    set_channel(rx_node, first)
    for channel, antenna in ((first, 1), (second, 0)):
        set_channel(tx_node, channel)
        transmit(tx_node, rx_node, channel, True, antenna=antenna)

    # Band edges of the 2.4 GHz 802.15.4 band, one packet each. Last, since it replaces the configured pair.
    # The edges are a pair like any other: the lower channel is received on antenna 1 and the upper on antenna 0.
    enable_rx(rx_node, False)
    band_low, band_high = SERIES2_BAND_EDGES
    configure_rx_channel_pair(rx_node, band_low, band_high)
    set_channel(rx_node, band_low)
    enable_rx(rx_node, True)
    for channel, antenna in ((band_low, 1), (band_high, 0)):
        set_channel(tx_node, channel)
        transmit(tx_node, rx_node, channel, True, antenna=antenna)
    enable_rx(rx_node, False)

    # The SYNC1 option set above stays on the transmitter. The tests that follow listen with dual sync off.
    test_lib.write_line(tx_node, "configTxOptions 0")
    test_lib.wait_for(tx_node, "\\(configTxOptions\\)", endline=True)

def set_802154_fields(node, pan_id, short_id):
    test_lib.write_line(node, f"setpanid802154 {pan_id} 0")
    test_lib.wait_for(node, "\\{802.15.4PanId:Success\\}")
    test_lib.write_line(node, f"setshortaddr802154 {short_id} 0")
    test_lib.wait_for(node, "\\{802.15.4ShortAddress:Success\\}")

# Data frame with ACK request, short addresses, PAN 0x5555, destination 0xAAAA.
ACK_REQUEST_PAYLOAD = "settxpayload 0 14 0x23 0x88 0xbe 0x55 0x55 0xAA 0xAA 0x55 0x55 0xAA 0xAA 0x04"

# Returns the RX duty cycling PHY id. The test fails when the image does not list it,
# the image has to be built with the RX duty cycling component.
def rx_duty_cycling_phy(node):
    test_lib.write_line(node, "list2p4Ghz802154Configs")
    line = test_lib.wait_for(node, r"\(list2p4Ghz802154Configs\)", endline=True)
    phy = find_phy_id(line, "IEEE802154_2P4_MODE_RX_DUTY_CYCLING")
    if phy is None:
        test_lib.fail(f"IEEE802154_2P4_MODE_RX_DUTY_CYCLING is not listed in this image: {line}")
    return phy

# Single channel RX duty cycling: the FSW sleeps the receiver between noise detector windows.
# Frames that start while the demodulator is off are joined once it is back on, or lost.
def test_rxdc_1ch_rx(rx_node, tx_node, phy):
    prepare_channel_switching_nodes(rx_node, tx_node, phy, None, "0")
    set_channel(rx_node, 13)
    enable_rx(rx_node, True)
    set_channel(tx_node, 13)
    # The transmitter is not aligned to the duty cycle, so frames land at different points in it.
    # All of them must be received on the first attempt, there is no retry here.
    for _ in range(10):
        transmit(tx_node, rx_node, 13, True)

    # A frame on another channel is not received.
    set_channel(tx_node, 20)
    transmit(tx_node, rx_node, 20, False, attempts=6)

    # Stopping RX stops the duty cycle, and starting it again restarts it.
    enable_rx(rx_node, False)
    set_channel(tx_node, 13)
    transmit(tx_node, rx_node, 13, False, attempts=6)
    enable_rx(rx_node, True)
    for _ in range(3):
        transmit(tx_node, rx_node, 13, True)

    # The duty cycle also runs on another channel.
    enable_rx(rx_node, False)
    set_channel(rx_node, 24)
    enable_rx(rx_node, True)
    set_channel(tx_node, 24)
    for _ in range(3):
        transmit(tx_node, rx_node, 24, True)
    enable_rx(rx_node, False)

# The duty cycling node receives a frame and sends the auto ACK. The ACK has to go out while the
# FSW owns the receiver, and the duty cycle has to restart after it.
def test_rxdc_1ch_txack(rx_node, tx_node, phy):
    prepare_channel_switching_nodes(rx_node, tx_node, phy, None, "0")
    for node in (rx_node, tx_node):
        test_lib.write_line(node, "setPromiscuousMode 0")
        test_lib.wait_for(node, "\\{PromiscuousMode:Disabled\\}")
    set_802154_fields(rx_node, "0x5555", "0xAAAA")
    set_channel(rx_node, 14)
    enable_rx(rx_node, True)
    set_channel(tx_node, 14)
    test_lib.write_line(tx_node, "configTxOptions 1")
    test_lib.wait_for(tx_node, "\\{waitForAck:True\\}")
    test_lib.write_line(tx_node, ACK_REQUEST_PAYLOAD)
    for _ in range(5):
        test_lib.write_line(tx_node, "tx 1")
        test_lib.wait_for(tx_node, "\\(rxPacket\\).*\\{isAck:True\\}", endline=True)
    enable_rx(rx_node, False)

# The duty cycling node transmits a frame that asks for an ACK, and receives the ACK while duty cycling.
def test_rxdc_1ch_rxack(rx_node, tx_node, phy):
    prepare_channel_switching_nodes(rx_node, tx_node, phy, None, "0")
    set_802154_fields(tx_node, "0x5555", "0xAAAA")
    test_lib.write_line(tx_node, "setPromiscuousMode 0")
    test_lib.wait_for(tx_node, "\\{PromiscuousMode:Disabled\\}")
    test_lib.write_line(rx_node, "setPromiscuousMode 0")
    test_lib.wait_for(rx_node, "\\{PromiscuousMode:Disabled\\}")
    set_channel(rx_node, 11)
    set_channel(tx_node, 11)
    enable_rx(tx_node, True)
    enable_rx(rx_node, True)
    test_lib.write_line(rx_node, "configTxOptions 1")
    test_lib.wait_for(rx_node, "\\{waitForAck:True\\}")
    test_lib.write_line(rx_node, ACK_REQUEST_PAYLOAD)
    for _ in range(5):
        test_lib.write_line(rx_node, "tx 1")
        test_lib.wait_for(rx_node, "\\(rxPacket\\).*\\{isAck:True\\}", endline=True)
    enable_rx(rx_node, False)
    enable_rx(tx_node, False)

# Supports passing both a single board/UART/ELF and a pair of boards/UARTs/ELFs.
# If only a single board/UART/ELF is passed, it will be used for both nodes.
def parse_arguments():
    boards, uarts, elfs = test_lib.parse_arguments()
    board1 = boards[0]
    board2 = boards[1] if len(boards) > 1 else board1
    uart1 = uarts[0]
    uart2 = uarts[1] if len(uarts) > 1 else uart1
    elf1 = elfs[0]
    elf2 = elfs[1] if len(elfs) > 1 else elf1
    return board1, board2, uart1, uart2, elf1, elf2

################################################
# Main
################################################

board1, board2, uart1, uart2, elf1, elf2 = parse_arguments()
test_lib.create_emulation(debug=DEBUG, quantum_time=QUANTUM_TIME)

node1 = test_lib.create_node("node1", board1, elf1, uart1, tester_timeout=TESTER_TIMEOUT)
node2 = test_lib.create_node("node2", board2, elf2, uart2, tester_timeout=TESTER_TIMEOUT)

test_lib.wait_for(node1, PROMPT)
test_lib.wait_for(node2, PROMPT)

################################################
# Basic Communication Test

check_radio_state(node1, "Rx")
check_radio_state(node2, "Rx")

# Nodes on the same channel: send packets, expect reception
set_channel(node1, 5)
set_channel(node2, 5)
send_packet(node1, node2, True)
send_packet(node2, node1, True)

# Nodes on different channels: send packets, expect NO reception
set_channel(node2, 7)
send_packet(node1, node2, False)
send_packet(node2, node1, False)

# Nodes on the same channel: send packets, expect reception
set_channel(node2, 5)
send_packet(node1, node2, True)
send_packet(node2, node1, True)

# Node 2 radio is off: send a packet, expect NO reception
enable_rx(node2, False)
check_radio_state(node2, "Idle")
send_packet(node1, node2, False)

################################################
# Auto ACK Test

# Node 1 (RX) config
enable_rx(node1, False)
configure_802154_mode(node1)
set_channel(node1, 24)
set_802154_fields(node1, "0x5555", "0xAAAA")
enable_rx(node1, True)

# Node 2 (TX) config
enable_rx(node2, False)
configure_802154_mode(node2)
set_channel(node2, 24)
test_lib.write_line(node2, "configTxOptions 1")
test_lib.wait_for(node2, "\\{waitForAck:True\\}")

# Node 2 TX a packet to Node 1, gets an ACK back
test_lib.write_line(node2, "settxpayload 0 14 0x23 0x88 0xbe 0x55 0x55 0xAA 0xAA 0x55 0x55 0xAA 0xAA 0x04")
test_lib.write_line(node2, "tx 1")
test_lib.wait_for(node2, "\\(rxPacket\\).*\\{isAck:True\\}", endline=True)

################################################
# Series 2 (xG24, xG26) fast channel switching, with antenna checks
if board1 in ("brd4186c", "brd4116a"):
    test_series2_rx_channel_switching(node2, node1)

################################################
# Series 3 (sixg301) fast channel switching
if board1 in ("brd4407a",):
    test_series3_rx_channel_switching(node2, node1)

################################################
# xG26 and sixg301 High bandwidth PHY
if board1 in ("brd4407a", "brd4116a"):
    test_rx_2mbps_phy(node2, node1)

################################################
# xG26 and sixg301 mode switch from 250 kbps to 2 Mbps
if board1 in ("brd4407a", "brd4116a"):
    test_rx_mode_switch(node2, node1)

################################################
# Series3 (sixg301) RX duty cycling
if board1 == "brd4407a":
    rxdc_phy = rx_duty_cycling_phy(node2)
    test_rxdc_1ch_rx(node2, node1, rxdc_phy)
    test_rxdc_1ch_txack(node2, node1, rxdc_phy)
    test_rxdc_1ch_rxack(node2, node1, rxdc_phy)

