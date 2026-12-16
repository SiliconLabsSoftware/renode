*** Settings ***
Resource                      ${RENODEKEYWORDS}
Resource                      common_keywords.robot
# Renode's Setup imports the remote library. Replacing it drops Open Log File,
# Execute Command, and Reset Emulation.
Suite Setup                   Run Keywords    Setup    AND    Select LPW Model

*** Comments ***
Over-the-air receive coverage for one SiLabs LPW model, selected by LPW_MODEL. A pair (or triple)
of machines is connected through an IEEE 802.15.4 medium and driven by RAC FORCESTATE, so the
tests exercise the radio model rather than firmware.

The suite covers the happy path, late-preamble join, and the main drop reasons: wrong channel,
receiver idle, incompatible PHY, sync mismatch, TX abort, retune-away, joining after the
packet is gone, and co-channel collisions.

*** Variables ***
# The LPW_MODEL variable selects the model under test: xg22, xg24 or xg301.
# Pass it from the command line to cover a model other than the default:
# renode-test --variable LPW_MODEL:xg22 tests/peripherals/SiLabs/LPW_RX.robot
${LPW_MODEL}                   xg301
${PLATFORM_FILE}               platforms/boards/silabs/brd1019a.repl
${FRC_BLOCK_ADDRESS}           0xA0204000
${RAC_BLOCK_ADDRESS}           0xA0220000
${BUFC_BLOCK_ADDRESS}          0xA0300000
${TX_MODEM_BLOCK_ADDRESS}      0xA0214000
${RX_MODEM_BLOCK_ADDRESS}      0xA0214000
${SYNTH_BLOCK_ADDRESS}         0xA0218000
${BUFC_RAM_ADDRESS}            0x20000000
${FRC_DFLCTRL_REG}             0x000C
${FRC_WCNTCMP0_REG}            0x0020
${FRC_FCD0_REG}                0x0110
${RAC_FORCESTATE_REG}          0x0018
${RAC_FORCESTATE_RXSEARCH}     0x2
${RAC_FORCESTATE_TX}           0x6
${RAC_FORCESTATE_OFF}          0x0
${MODULATOR_TXBR_REG}          0x0078
${MODULATOR_TXBR_VALUE}        0xD20D
# Some models' MOD.TXCTRL resets with BR2M clear (interp factor 4). The suite's
# TXBR and join times assume ~1Mbps, which needs BR2M set. 0 means "do not write".
${MODULATOR_TXCTRL_SET_REG}    0x0
${MODULATOR_BR2M_BIT}          0x2
# Roughly half of the default baud, well outside the 5% decode-compatibility tolerance.
${MODULATOR_TXBR_HALF}         0x6906
${MODEM_CTRL0_REG}             0x005C
${MODEM_CTRL1_REG}             0x0060
${MODEM_CTRL0_CODING_SHIFT}    4
${MODEM_CODING_LINECODE}       3
# SYNCBITS=7 => 8-bit sync word (one byte).
${MODEM_SYNCBITS_8}            7
${MODEM_PREAMBLE_REG}          0x0084
# TXBASES=8000, BASEBITS=0 => 8000 preamble bits, about 8ms at ~1Mbps (exact airtime
# varies a bit by model HFXO / TXBR programming).
${MODEM_PREAMBLE_VALUE}        0x1F400000
${MODEM_SYNC0_REG}             0x0480
${MODEM_SYNC_CUSTOM}           0xAA
${SYNTH_FREQ_REG}              0x0030
${SYNTH_FREQ_CHANNEL_A}        0x01000000
${SYNTH_FREQ_CHANNEL_B}        0x01080000
${BUFC_BUF0_CTRL_REG}          0x000C
# SIZE field: 64 << SIZE bytes. The reset value gives 64 bytes, too small for a long frame.
${BUFC_SIZE_256}               0x2
${BUFC_BUF0_ADDR_REG}          0x0010
${BUFC_BUF0_WRITEOFFSET_REG}   0x0014
${BUFC_BUF0_READOFFSET_REG}    0x0018
${BUFC_BUFFER_STRIDE}          0x40
${FCD_BUFFER_SHIFT}            8
${SYNC_PREFIX}                 00
${SYNC_PREFIX_CUSTOM}          AA
# Well before half of the ~8ms preamble, so enough of it is still ahead to lock onto.
${JOIN_DURING_PREAMBLE}        0.001
# Past half of the preamble on every model, so too little of it is left to lock onto.
${JOIN_LATE_IN_PREAMBLE}       0.006
# After the whole preamble on every model: the sync word is already on air.
${JOIN_AFTER_SYNC}             0.0084
# Long enough that aborting after JOIN_AFTER_SYNC still lands in the payload, not after TX done.
${LONG_FRAME_BYTES}            200
# Into the payload of a LONG_FRAME_BYTES frame on every model: the sync word has been detected and the frame is still on air.
${IN_PAYLOAD}                  0.0090
${RX_SETTLE}                   0.030
# RAC radio state machine registers, only used by the RSM tests below.
# xg301 overrides them in Select LPW Model.
# RSM_RXSEARCH_GATED is True where the RSM defers RXSEARCH exits until the SEQIF handshake is cleared.
# The handshake tests below only run on those models.
${RSM_RXSEARCH_GATED}          ${False}
${RAC_RXENSRCEN_REG}           0x0008
${RAC_COMMAND_REG}             0x000C
${RAC_SEQIF_REG}               0x0024
${RAC_STATUS_REG}              0x006C
${RAC_CMD_TXEN}                0x1
${RAC_SWRXEN}                  0x1
${RAC_STATE_SHIFT}             24
${RAC_STATE_RXSEARCH}          2
${RAC_STATE_RXFRAME}           3
${RAC_STATE_RXWRAPUP}          4
# Antenna diversity registers, only used by the Select-First tests, which run on xg24 only
${MODEM_STATUS_REG}            0x0018
${MODEM_ANTSEL_BIT}            5
${MODEM_CTRL3_REG}             0x0058
${MODEM_CTRL3_ANTDIVMODE_ANTENNA1}     0x100
${MODEM_CTRL3_ANTDIVMODE_ANTSELFIRST}  0x200
${MODEM_DEMODFSMSTATUS_REG}    0x0038
${MODEM_TIMING_REG}            0x0080
# TIMINGBASES in bits 11:8. The PHY of the suite runs at 1 Mbaud with one baud per symbol, so
# 8 bases are an 8 us detection window.
${MODEM_TIMING_8_BASES}        0x800
${MODEM_TIMING_NO_BASES}       0x0
${ANTDIV_WINDOW}               0.000008
# Read the antenna in the middle of the second dwell, away from the boundaries
${ANTDIV_FIRST_WINDOW_MIDDLE}  0.000012
${ANTDIV_STATE_IDLE}           0
${ANTDIV_STATE_FIRST_ANT0}     1
${ANTDIV_STATE_TIMSEARCH_ANT0}  3
${ANTDIV_STATE_TIMSEARCH_ANT1}  4
${ANTDIV_STATE_TIMDET_ANT0}    5
${ANTDIV_STATE_TIMDET_ANT1}    6
${ANTDIV_STATE_MANUAL}         15

*** Keywords ***
Select LPW Model
    IF  '${LPW_MODEL}' == 'xg22'
        Set Suite Variable      ${PLATFORM_FILE}              platforms/boards/silabs/brd4182a.repl
        Set Suite Variable      ${FRC_BLOCK_ADDRESS}          0xA8004000
        Set Suite Variable      ${RAC_BLOCK_ADDRESS}          0xA8020000
        Set Suite Variable      ${RAC_FORCESTATE_TX}          0x9
        Set Suite Variable      ${BUFC_BLOCK_ADDRESS}         0xAA000000
        Set Suite Variable      ${BUFC_BUF0_CTRL_REG}         0x000C
        Set Suite Variable      ${BUFC_BUF0_ADDR_REG}         0x0010
        Set Suite Variable      ${BUFC_BUF0_WRITEOFFSET_REG}  0x0014
        Set Suite Variable      ${BUFC_BUF0_READOFFSET_REG}   0x0018
        Set Suite Variable      ${TX_MODEM_BLOCK_ADDRESS}     0xA8014000
        Set Suite Variable      ${RX_MODEM_BLOCK_ADDRESS}     0xA8014000
        Set Suite Variable      ${SYNTH_BLOCK_ADDRESS}        0xA8018000
        Set Suite Variable      ${FRC_DFLCTRL_REG}            0x000C
        Set Suite Variable      ${FRC_WCNTCMP0_REG}           0x0020
        Set Suite Variable      ${FRC_FCD0_REG}               0x0104
        Set Suite Variable      ${MODULATOR_TXBR_REG}         0x0058
        Set Suite Variable      ${MODULATOR_TXBR_VALUE}       0x00080027
        Set Suite Variable      ${MODULATOR_TXBR_HALF}        0x0008004E
        Set Suite Variable      ${MODEM_CTRL0_REG}            0x0020
        Set Suite Variable      ${MODEM_CTRL1_REG}            0x0024
        Set Suite Variable      ${MODEM_PREAMBLE_REG}         0x0064
        Set Suite Variable      ${MODEM_SYNC0_REG}            0x0068
        Set Suite Variable      ${SYNTH_FREQ_REG}             0x0034
        Set Suite Variable      ${JOIN_AFTER_SYNC}             0.0084
    ELSE IF  '${LPW_MODEL}' == 'xg24'
        Set Suite Variable      ${PLATFORM_FILE}              platforms/boards/silabs/brd4186c.repl
        Set Suite Variable      ${FRC_BLOCK_ADDRESS}          0xA8004000
        Set Suite Variable      ${RAC_BLOCK_ADDRESS}          0xA8020000
        Set Suite Variable      ${RAC_FORCESTATE_TX}          0x9
        Set Suite Variable      ${BUFC_BLOCK_ADDRESS}         0xAA000000
        Set Suite Variable      ${BUFC_BUF0_CTRL_REG}         0x000C
        Set Suite Variable      ${BUFC_BUF0_ADDR_REG}         0x0010
        Set Suite Variable      ${BUFC_BUF0_WRITEOFFSET_REG}  0x0014
        Set Suite Variable      ${BUFC_BUF0_READOFFSET_REG}   0x0018
        Set Suite Variable      ${TX_MODEM_BLOCK_ADDRESS}     0xA8014000
        Set Suite Variable      ${RX_MODEM_BLOCK_ADDRESS}     0xA8014000
        Set Suite Variable      ${SYNTH_BLOCK_ADDRESS}        0xA8018000
        Set Suite Variable      ${FRC_DFLCTRL_REG}            0x000C
        Set Suite Variable      ${FRC_WCNTCMP0_REG}           0x0020
        Set Suite Variable      ${FRC_FCD0_REG}               0x0108
        Set Suite Variable      ${MODULATOR_TXBR_REG}         0x0068
        Set Suite Variable      ${MODULATOR_TXBR_VALUE}       0x00080027
        Set Suite Variable      ${MODULATOR_TXBR_HALF}        0x0008004E
        Set Suite Variable      ${MODEM_CTRL0_REG}            0x004C
        Set Suite Variable      ${MODEM_CTRL1_REG}            0x0050
        Set Suite Variable      ${MODEM_PREAMBLE_REG}         0x0074
        Set Suite Variable      ${MODEM_SYNC0_REG}            0x0078
        Set Suite Variable      ${SYNTH_FREQ_REG}             0x0034
        Set Suite Variable      ${JOIN_AFTER_SYNC}             0.0084
    ELSE IF  '${LPW_MODEL}' == 'xg301'
        Set Suite Variable      ${PLATFORM_FILE}              platforms/boards/silabs/brd1019a.repl
        Set Suite Variable      ${FRC_BLOCK_ADDRESS}          0xA0204000
        Set Suite Variable      ${RAC_BLOCK_ADDRESS}          0xA0220000
        Set Suite Variable      ${RAC_FORCESTATE_TX}          0x6
        Set Suite Variable      ${BUFC_BLOCK_ADDRESS}         0xA0300000
        Set Suite Variable      ${BUFC_BUF0_CTRL_REG}         0x000C
        Set Suite Variable      ${BUFC_BUF0_ADDR_REG}         0x0010
        Set Suite Variable      ${BUFC_BUF0_WRITEOFFSET_REG}  0x0014
        Set Suite Variable      ${BUFC_BUF0_READOFFSET_REG}   0x0018
        Set Suite Variable      ${TX_MODEM_BLOCK_ADDRESS}     0xA0214000
        Set Suite Variable      ${RX_MODEM_BLOCK_ADDRESS}     0xA0214000
        Set Suite Variable      ${SYNTH_BLOCK_ADDRESS}        0xA0218000
        Set Suite Variable      ${FRC_DFLCTRL_REG}            0x000C
        Set Suite Variable      ${FRC_WCNTCMP0_REG}           0x0020
        Set Suite Variable      ${FRC_FCD0_REG}               0x0110
        Set Suite Variable      ${MODULATOR_TXBR_REG}         0x0078
        Set Suite Variable      ${MODULATOR_TXBR_VALUE}       0xD20D
        Set Suite Variable      ${MODULATOR_TXBR_HALF}        0x6906
        Set Suite Variable      ${MODEM_CTRL0_REG}            0x005C
        Set Suite Variable      ${MODEM_CTRL1_REG}            0x0060
        Set Suite Variable      ${MODEM_PREAMBLE_REG}         0x0084
        Set Suite Variable      ${MODEM_SYNC0_REG}            0x0480
        Set Suite Variable      ${SYNTH_FREQ_REG}             0x0030
        Set Suite Variable      ${JOIN_AFTER_SYNC}             0.0084
        Set Suite Variable      ${RSM_RXSEARCH_GATED}             ${True}
        Set Suite Variable      ${RAC_COMMAND_REG}            0x0010
        Set Suite Variable      ${RAC_SEQIF_REG}              0x0028
        Set Suite Variable      ${RAC_STATUS_REG}             0x000C
    ELSE
        Fail                    Unsupported LPW_MODEL: ${LPW_MODEL}
    END

Create Wireless Pair
    Reset Emulation
    Execute Command             emulation SetGlobalSerialExecution true
    Execute Command             emulation SetQuantum "0.000050"
    Execute Command             emulation CreateIEEE802_15_4Medium "wireless"
    Create Log Tester           1
    Execute Command             logLevel 1
    Create Radio Node           tx
    Create Radio Node           rx
    Execute Command             connector Connect sysbus.radio wireless  machine=tx
    Execute Command             connector Connect sysbus.radio wireless  machine=rx

Create Wireless Triple
    Create Wireless Pair
    Create Radio Node           tx2
    Execute Command             connector Connect sysbus.radio wireless  machine=tx2

Create Radio Node
    [Arguments]  ${name}
    Execute Command             mach create "${name}"
    Execute Command             machine LoadPlatformDescription @${PLATFORM_FILE}  machine=${name}
    Execute Command             cpu IsHalted true  machine=${name}
    Configure Phy               ${name}
    Configure Long Preamble     ${name}

Configure Phy
    [Arguments]  ${name}  ${txbr}=${MODULATOR_TXBR_VALUE}
    ${addr}=                    Evaluate  ${TX_MODEM_BLOCK_ADDRESS} + ${MODULATOR_TXBR_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} ${txbr}  machine=${name}
    IF  ${MODULATOR_TXCTRL_SET_REG} != 0
        ${txctrl}=              Evaluate  ${TX_MODEM_BLOCK_ADDRESS} + ${MODULATOR_TXCTRL_SET_REG}
        Execute Command         sysbus WriteDoubleWord ${txctrl} ${MODULATOR_BR2M_BIT}  machine=${name}
    END

Configure Long Preamble
    [Arguments]  ${name}
    ${addr}=                    Evaluate  ${TX_MODEM_BLOCK_ADDRESS} + ${MODEM_PREAMBLE_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} ${MODEM_PREAMBLE_VALUE}  machine=${name}

Configure Sync Word
    [Arguments]  ${name}  ${sync}
    ${tx_ctrl1}=                Evaluate  ${TX_MODEM_BLOCK_ADDRESS} + ${MODEM_CTRL1_REG}
    ${rx_ctrl1}=                Evaluate  ${RX_MODEM_BLOCK_ADDRESS} + ${MODEM_CTRL1_REG}
    Execute Command             sysbus WriteDoubleWord ${tx_ctrl1} ${MODEM_SYNCBITS_8}  machine=${name}
    Execute Command             sysbus WriteDoubleWord ${rx_ctrl1} ${MODEM_SYNCBITS_8}  machine=${name}
    ${tx_sync0}=                Evaluate  ${TX_MODEM_BLOCK_ADDRESS} + ${MODEM_SYNC0_REG}
    ${rx_sync0}=                Evaluate  ${RX_MODEM_BLOCK_ADDRESS} + ${MODEM_SYNC0_REG}
    Execute Command             sysbus WriteDoubleWord ${tx_sync0} ${sync}  machine=${name}
    Execute Command             sysbus WriteDoubleWord ${rx_sync0} ${sync}  machine=${name}

Select Linecode Phy
    [Arguments]  ${name}
    ${addr}=                    Evaluate  ${TX_MODEM_BLOCK_ADDRESS} + ${MODEM_CTRL0_REG}
    ${current}=                 Execute Command  sysbus ReadDoubleWord ${addr}  machine=${name}
    ${value}=                   Evaluate  (int(${current}) & ~(0x3 << ${MODEM_CTRL0_CODING_SHIFT})) | (${MODEM_CODING_LINECODE} << ${MODEM_CTRL0_CODING_SHIFT})
    Execute Command             sysbus WriteDoubleWord ${addr} ${value}  machine=${name}

Tune Channel
    [Arguments]  ${name}  ${freq}
    ${addr}=                    Evaluate  ${SYNTH_BLOCK_ADDRESS} + ${SYNTH_FREQ_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} ${freq}  machine=${name}

Force State
    [Arguments]  ${name}  ${state}
    ${addr}=                    Evaluate  ${RAC_BLOCK_ADDRESS} + ${RAC_FORCESTATE_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} ${state}  machine=${name}

Prepare Tx Frame
    [Arguments]  ${name}  ${nbytes}=4
    Configure Fixed Frame Length  ${name}  ${nbytes}
    Write Frame Descriptor      ${name}  0  ${nbytes}  0
    IF  ${nbytes} == 4
        Load Bufc Buffer        ${name}  0  0x11  0x22  0x33  0x44
    ELSE
        Write Bufc Register     ${name}  0  ${BUFC_BUF0_CTRL_REG}  ${BUFC_SIZE_256}
        @{bytes}=               Evaluate  ["0x11"] * ${nbytes}
        Load Bufc Buffer        ${name}  0  @{bytes}
    END

Configure Fixed Frame Length
    [Arguments]  ${name}  ${bytes}
    ${addr}=                    Evaluate  ${FRC_BLOCK_ADDRESS} + ${FRC_DFLCTRL_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} 0  machine=${name}
    ${framelength}=             Evaluate  ${bytes} - 1
    ${addr}=                    Evaluate  ${FRC_BLOCK_ADDRESS} + ${FRC_WCNTCMP0_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} ${framelength}  machine=${name}

Write Frame Descriptor
    [Arguments]  ${name}  ${index}  ${words}  ${buffer}
    ${value}=                   Evaluate  (${words} - 1) | (${buffer} << ${FCD_BUFFER_SHIFT})
    ${offset}=                  Evaluate  ${FRC_FCD0_REG} + 4 * ${index}
    ${addr}=                    Evaluate  ${FRC_BLOCK_ADDRESS} + ${offset}
    Execute Command             sysbus WriteDoubleWord ${addr} ${value}  machine=${name}

Load Bufc Buffer
    [Arguments]  ${name}  ${buffer}  @{bytes}
    ${ram_address}=             Evaluate  ${BUFC_RAM_ADDRESS} + ${buffer} * 0x100
    ${nbytes}=                  Get Length  ${bytes}
    FOR  ${i}  IN RANGE  ${nbytes}
        ${byte}=                Evaluate  ${bytes}[${i}]
        ${addr}=                Evaluate  ${ram_address} + ${i}
        Execute Command         sysbus WriteByte ${addr} ${byte}  machine=${name}
    END
    Write Bufc Register         ${name}  ${buffer}  ${BUFC_BUF0_ADDR_REG}  ${ram_address}
    Write Bufc Register         ${name}  ${buffer}  ${BUFC_BUF0_READOFFSET_REG}  0
    Write Bufc Register         ${name}  ${buffer}  ${BUFC_BUF0_WRITEOFFSET_REG}  ${nbytes}

Write Bufc Register
    [Arguments]  ${name}  ${buffer}  ${offset}  ${value}
    ${addr}=                    Evaluate  ${BUFC_BLOCK_ADDRESS} + ${offset} + ${buffer} * ${BUFC_BUFFER_STRIDE}
    Execute Command             sysbus WriteDoubleWord ${addr} ${value}  machine=${name}

Start Tx
    [Arguments]  ${name}  ${nbytes}=4
    Prepare Tx Frame            ${name}  ${nbytes}
    Execute Command             emulation RunFor "0.0001"
    Force State                 ${name}  ${RAC_FORCESTATE_TX}

Skip Unless RxSearch Handshake Is Gated
    Skip If                     not ${RSM_RXSEARCH_GATED}  ${LPW_MODEL} does not gate RXSEARCH exits on the SEQIF handshake

Enable Software Rx
    [Arguments]  ${name}
    ${addr}=                    Evaluate  ${RAC_BLOCK_ADDRESS} + ${RAC_RXENSRCEN_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} ${RAC_SWRXEN}  machine=${name}

Assert Tx Enable
    [Arguments]  ${name}
    ${addr}=                    Evaluate  ${RAC_BLOCK_ADDRESS} + ${RAC_COMMAND_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} ${RAC_CMD_TXEN}  machine=${name}

# Firmware clears every RAC sequencer handshake flag (SEQIF) once it has serviced the state.
# The CPU is halted in this suite, so the test plays that role.
Clear Sequencer Handshake
    [Arguments]  ${name}
    ${addr}=                    Evaluate  ${RAC_BLOCK_ADDRESS} + ${RAC_SEQIF_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} 0  machine=${name}

Radio State Should Be
    [Arguments]  ${name}  ${expected}
    ${addr}=                    Evaluate  ${RAC_BLOCK_ADDRESS} + ${RAC_STATUS_REG}
    ${raw}=                     Execute Command  sysbus ReadDoubleWord ${addr}  machine=${name}
    ${state}=                   Evaluate  (int($raw.strip().replace('_', ''), 0) >> ${RAC_STATE_SHIFT}) & 0xF
    Should Be Equal As Integers  ${state}  ${expected}  Radio state is ${state}, expected ${expected} (STATUS=${raw})

Skip Unless Antenna Diversity Is Modeled
    Skip If                     '${LPW_MODEL}' != 'xg24'  Select-First antenna diversity is only modeled on xg24 and xg26

Create Antenna Diversity Pair
    Create Wireless Pair
    # The detection window is a few microseconds, so the machines have to advance in smaller steps
    Execute Command             emulation SetQuantum "0.000004"

Configure Select First
    [Arguments]  ${name}  ${timing}=${MODEM_TIMING_8_BASES}
    ${addr}=                    Evaluate  ${RX_MODEM_BLOCK_ADDRESS} + ${MODEM_TIMING_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} ${timing}  machine=${name}
    ${addr}=                    Evaluate  ${RX_MODEM_BLOCK_ADDRESS} + ${MODEM_CTRL3_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} ${MODEM_CTRL3_ANTDIVMODE_ANTSELFIRST}  machine=${name}

Read Modem Register
    [Arguments]  ${name}  ${offset}
    ${addr}=                    Evaluate  ${RX_MODEM_BLOCK_ADDRESS} + ${offset}
    ${raw}=                     Execute Command  sysbus ReadDoubleWord ${addr}  machine=${name}
    ${value}=                   Evaluate  int($raw.strip().replace('_', ''), 0)
    RETURN                      ${value}

Antenna Should Be
    [Arguments]  ${name}  ${expected}
    ${status}=                  Read Modem Register  ${name}  ${MODEM_STATUS_REG}
    ${antenna}=                 Evaluate  (${status} >> ${MODEM_ANTSEL_BIT}) & 0x1
    Should Be Equal As Integers  ${antenna}  ${expected}  Antenna is ${antenna}, expected ${expected} (STATUS=${status})

Antenna Diversity State Should Be
    [Arguments]  ${name}  ${expected}
    ${raw}=                     Read Modem Register  ${name}  ${MODEM_DEMODFSMSTATUS_REG}
    ${state}=                   Evaluate  (${raw} >> 20) & 0xF
    Should Be Equal As Integers  ${state}  ${expected}  ANTDIVSTATE is ${state}, expected ${expected} (DEMODFSMSTATUS=${raw})

Frame Should Be Received
    [Arguments]  ${prefix}=${SYNC_PREFIX}
    Wait For Log Entry          Received at .*: ${prefix}-11-22-33-44  treatAsRegex=true

Frame Should Not Be Received
    Should Not Be In Log        Received at

*** Test Cases ***
On Channel Rx From Tx Start Succeeds Without Collision
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Frame Should Be Received
    Should Not Be In Log        RX already ongoing - collision

Matching Custom Sync Word Succeeds
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Configure Sync Word         tx  ${MODEM_SYNC_CUSTOM}
    Configure Sync Word         rx  ${MODEM_SYNC_CUSTOM}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Frame Should Be Received    ${SYNC_PREFIX_CUSTOM}

Off Channel Receiver Does Not Receive
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_B}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Frame Should Not Be Received

Receiver Idle During Transmission Does Not Receive
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Start Tx                    tx
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Frame Should Not Be Received

Incompatible Coding Drops
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Select Linecode Phy         rx
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Wait For Log Entry          Dropping: (incompatible PHY  timeout=1
    Frame Should Not Be Received

Incompatible Data Rate Drops
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Configure Phy               rx  ${MODULATOR_TXBR_HALF}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Wait For Log Entry          Dropping: (incompatible PHY  timeout=1
    Frame Should Not Be Received

Sync Word Mismatch Drops
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Configure Sync Word         tx  ${MODEM_SYNC_CUSTOM}
    Configure Sync Word         rx  0x00
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Wait For Log Entry          Dropping (SYNC MISMATCH)  timeout=1
    Frame Should Not Be Received

Enter RxSearch After Transmission Completes Does Not Receive
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Start Tx                    tx
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Execute Command             emulation RunFor "0.001"
    Frame Should Not Be Received

Retune During Preamble Succeeds
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_B}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${JOIN_DURING_PREAMBLE}"
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Frame Should Be Received

Retune Late In Preamble Drops
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_B}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${JOIN_LATE_IN_PREAMBLE}"
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Wait For Log Entry          Dropping.*insufficient preamble  timeout=1  treatAsRegex=true
    Frame Should Not Be Received

Retune After Sync Drops
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_B}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${JOIN_AFTER_SYNC}"
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Wait For Log Entry          Dropping.*insufficient preamble  timeout=1  treatAsRegex=true
    Frame Should Not Be Received

Enter RxSearch Mid Preamble Succeeds
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Start Tx                    tx
    Execute Command             emulation RunFor "${JOIN_DURING_PREAMBLE}"
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Frame Should Be Received

Retune Away Before Sync Drops
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${JOIN_DURING_PREAMBLE}"
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_B}
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Wait For Log Entry          Dropping (retuned away before sync)  timeout=1
    Frame Should Not Be Received

Tx Abort During Preamble Drops
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${JOIN_DURING_PREAMBLE}"
    Force State                 tx  ${RAC_FORCESTATE_OFF}
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Wait For Log Entry          Dropping (TX was aborted)  timeout=1
    Frame Should Not Be Received

Tx Abort During Payload Drops
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx  ${LONG_FRAME_BYTES}
    Execute Command             emulation RunFor "${JOIN_AFTER_SYNC}"
    Force State                 tx  ${RAC_FORCESTATE_OFF}
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Wait For Log Entry          Dropping (TX was aborted)  timeout=1
    Frame Should Not Be Received

Second Transmitter Collides With Ongoing Rx
    Create Wireless Triple
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                tx2  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                    tx
    Execute Command             emulation RunFor "${JOIN_DURING_PREAMBLE}"
    Start Tx                    tx2
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Wait For Log Entry          RX already ongoing - collision  timeout=1
    Wait For Log Entry          Dropping (PRE/SYNC COLLISION)  timeout=1
    Frame Should Not Be Received

Join While Two Packets Are On Air Drops
    Create Wireless Triple
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                tx2  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Start Tx                    tx
    Start Tx                    tx2
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Execute Command             emulation RunFor "${RX_SETTLE}"
    Wait For Log Entry          RX starting with co-channel interference already on air  timeout=1
    Wait For Log Entry          Dropping (PRE/SYNC COLLISION)  timeout=1
    Frame Should Not Be Received

Frame Detected During Pending RxSearch Handshake Enters RxFrame Once Cleared
    [Documentation]  The RSM leaves RXSEARCH on framedet (priority 1) once the RXSEARCH handshake is cleared.
    Skip Unless RxSearch Handshake Is Gated
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Enable Software Rx          rx
    Start Tx                    tx  ${LONG_FRAME_BYTES}
    Execute Command             emulation RunFor "${IN_PAYLOAD}"
    # The sync word is on air but the RXSEARCH handshake is still pending, so the RSM must not move yet.
    Radio State Should Be       rx  ${RAC_STATE_RXSEARCH}
    Clear Sequencer Handshake   rx
    Radio State Should Be       rx  ${RAC_STATE_RXFRAME}

Tx Enable During Pending RxSearch Handshake Enters RxWrapUp Once Cleared
    [Documentation]  TXEN is a level in the RSM, so asserting it while the handshake is pending still exits RXSEARCH.
    Skip Unless RxSearch Handshake Is Gated
    Create Wireless Pair
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Enable Software Rx          rx
    Assert Tx Enable            rx
    Radio State Should Be       rx  ${RAC_STATE_RXSEARCH}
    Clear Sequencer Handshake   rx
    Radio State Should Be       rx  ${RAC_STATE_RXWRAPUP}

Tx Enable During Detected Frame Still Enters RxFrame
    [Documentation]  framedet (priority 1) wins over txen (priority 2), so the detected frame is received.
    Skip Unless RxSearch Handshake Is Gated
    Create Wireless Pair
    Tune Channel                tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel                rx  ${SYNTH_FREQ_CHANNEL_A}
    Force State                 rx  ${RAC_FORCESTATE_RXSEARCH}
    Enable Software Rx          rx
    Start Tx                    tx  ${LONG_FRAME_BYTES}
    Execute Command             emulation RunFor "${IN_PAYLOAD}"
    Assert Tx Enable            rx
    Clear Sequencer Handshake   rx
    Radio State Should Be       rx  ${RAC_STATE_RXFRAME}

Select First Switches Antenna Every Window
    Skip Unless Antenna Diversity Is Modeled
    Create Antenna Diversity Pair
    Configure Select First     rx
    Antenna Should Be          rx  0
    Antenna Diversity State Should Be  rx  ${ANTDIV_STATE_IDLE}
    Force State                rx  ${RAC_FORCESTATE_RXSEARCH}
    Antenna Diversity State Should Be  rx  ${ANTDIV_STATE_FIRST_ANT0}
    # the first window is over after 8 us and every one after that is 8 us as well
    Execute Command            emulation RunFor "${ANTDIV_FIRST_WINDOW_MIDDLE}"
    Antenna Should Be          rx  1
    Antenna Diversity State Should Be  rx  ${ANTDIV_STATE_TIMSEARCH_ANT1}
    Execute Command            emulation RunFor "${ANTDIV_WINDOW}"
    Antenna Should Be          rx  0
    Antenna Diversity State Should Be  rx  ${ANTDIV_STATE_TIMSEARCH_ANT0}
    Execute Command            emulation RunFor "${ANTDIV_WINDOW}"
    Antenna Should Be          rx  1
    Wait For Log Entry         Select-First armed.*window=8us  timeout=1  treatAsRegex=true

Select First Stops Outside RxSearch
    Skip Unless Antenna Diversity Is Modeled
    Create Antenna Diversity Pair
    Configure Select First     rx
    Force State                rx  ${RAC_FORCESTATE_RXSEARCH}
    Execute Command            emulation RunFor "${ANTDIV_FIRST_WINDOW_MIDDLE}"
    Antenna Should Be          rx  1
    Force State                rx  ${RAC_FORCESTATE_OFF}
    Antenna Diversity State Should Be  rx  ${ANTDIV_STATE_IDLE}
    # the antenna stays where it was and no longer moves
    Execute Command            emulation RunFor "${ANTDIV_WINDOW}"
    Antenna Should Be          rx  1
    Execute Command            emulation RunFor "${ANTDIV_WINDOW}"
    Antenna Should Be          rx  1

Fixed Antenna Mode Selects The Antenna
    Skip Unless Antenna Diversity Is Modeled
    Create Antenna Diversity Pair
    ${addr}=                   Evaluate  ${RX_MODEM_BLOCK_ADDRESS} + ${MODEM_CTRL3_REG}
    Execute Command            sysbus WriteDoubleWord ${addr} ${MODEM_CTRL3_ANTDIVMODE_ANTENNA1}  machine=rx
    Antenna Should Be          rx  1
    Antenna Diversity State Should Be  rx  ${ANTDIV_STATE_MANUAL}
    Force State                rx  ${RAC_FORCESTATE_RXSEARCH}
    Execute Command           emulation RunFor "${ANTDIV_FIRST_WINDOW_MIDDLE}"
    Antenna Should Be          rx  1

Frame Detection Mode 0 Does Not Hop
    Skip Unless Antenna Diversity Is Modeled
    Create Antenna Diversity Pair
    Configure Select First     rx  ${MODEM_TIMING_NO_BASES}
    Force State                rx  ${RAC_FORCESTATE_RXSEARCH}
    Execute Command            emulation RunFor "${ANTDIV_FIRST_WINDOW_MIDDLE}"
    Antenna Should Be          rx  0
    Antenna Diversity State Should Be  rx  ${ANTDIV_STATE_IDLE}
    Wait For Log Entry         frame detection mode 0  timeout=1

Select First Receives A Frame And Holds The Antenna
    Skip Unless Antenna Diversity Is Modeled
    Create Antenna Diversity Pair
    Tune Channel               tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel               rx  ${SYNTH_FREQ_CHANNEL_A}
    Configure Select First     rx
    Force State                rx  ${RAC_FORCESTATE_RXSEARCH}
    Start Tx                   tx
    # Detected during the preamble: the FSM stops hopping and keeps the antenna that detected it
    Execute Command            emulation RunFor "${JOIN_LATE_IN_PREAMBLE}"
    ${state}=                  Read Modem Register  rx  ${MODEM_DEMODFSMSTATUS_REG}
    ${state}=                  Evaluate  (${state} >> 20) & 0xF
    Should Be True             ${state} in (${ANTDIV_STATE_TIMDET_ANT0}, ${ANTDIV_STATE_TIMDET_ANT1})  ANTDIVSTATE is ${state}, expected TIMDET
    ${held}=                   Read Modem Register  rx  ${MODEM_STATUS_REG}
    Execute Command            emulation RunFor "${ANTDIV_WINDOW}"
    Execute Command            emulation RunFor "${ANTDIV_WINDOW}"
    ${still}=                  Read Modem Register  rx  ${MODEM_STATUS_REG}
    Should Be Equal As Integers  ${held}  ${still}
    Execute Command            emulation RunFor "${RX_SETTLE}"
    Frame Should Be Received

Select First Defers A Frame That Starts Inside A Window
    Skip Unless Antenna Diversity Is Modeled
    Create Antenna Diversity Pair
    Tune Channel               tx  ${SYNTH_FREQ_CHANNEL_A}
    Tune Channel               rx  ${SYNTH_FREQ_CHANNEL_A}
    Configure Select First     rx
    Force State                rx  ${RAC_FORCESTATE_RXSEARCH}
    # A window can only detect a frame that starts with it. A quantum that does not divide the window makes
    # the receiver learn about the frame in the middle of one.
    Execute Command            emulation SetQuantum "0.000003"
    Start Tx                   tx
    Wait For Log Entry         Deferring to the next antenna diversity window  timeout=1
    Frame Should Be Received
