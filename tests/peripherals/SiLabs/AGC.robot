*** Settings ***
Resource                      ${RENODEKEYWORDS}
Resource                      common_keywords.robot

*** Comments ***
AGC RSSI threshold tests for the LPW models.

CCATHRSH, RSSIHIGHTHRSH and RSSILOWTHRSH are 8-bit values in dB that the hardware compares with
RSSIINT, a signed 8-bit value. A negative threshold, e.g. -80 dB, is therefore written as 0xB0 and
has to be read back as -80, not 176.

With no transmitter on the air the interference queue reports a clear channel at -120 dBm and the
model adds a +50 dB offset, so every test below measures an RSSIINT of -70. Each threshold is
picked relative to that sample, on both sides of it, using negative values so that an unsigned
interpretation of the threshold gives the opposite result.

The measurement is started with AGC_CMD.RSSISTART while the radio sits in RX search, and it
completes after the RSSI measure period, hence the short run of the emulation.

The RSSI step interrupts compare two consecutive samples, so the step tests change the level the
interference queue reports between two measurements: -120 dBm for a clear channel and +20 dBm
for a busy one, a 140 dB step. Entering RX search takes the first sample, and Create Machine
always does that on a clear channel, so the level is changed after it. The step thresholds are
dB differences, so unlike the CCA and RSSI thresholds they are unsigned: 200 is a threshold
larger than the whole step, not -56.

*** Variables ***
# The LPW_MODEL variable selects the model under test: xg22, xg24 or xg301 so far.
# renode-test --variable LPW_MODEL:xg22 AGC.robot
${LPW_MODEL}                   xg24

# RSSIINT of a clear channel after the +50 dB offset: -120 dBm + 50 dB.
${CLEAR_CHANNEL_RSSI}          -70

${AGC_CTRL1_CCATHRSH_MASK}     0xFF
${AGC_CMD_RSSISTART}           0x1
${AGC_IF_RSSIVALID}            0x1
${AGC_IF_CCA}                  0x4
${AGC_IF_CCANODET}             0x1000
${AGC_IF_RSSIHIGH}             0x400
${AGC_IF_RSSILOW}              0x800
${AGC_IF_ALL_CLEARED}          0x0
${RSSI_MEASURE_TIME}           0.01

# The busy / clear levels differ by 140 dB. A step threshold of 200 is above that when read as
# unsigned, but it would be -56 if it were wrongly read as signed.
${AGC_IF_RSSIPOSSTEP}          0x8
${AGC_IF_RSSINEGSTEP}          0x10
${AGC_IF_SHORTRSSIPOSSTEP}     0x40
${AGC_MIRRORIF_SHORTRSSIPOSSTEP}  0x4
${STEP_THRESHOLD_SMALL}        10
${STEP_THRESHOLD_LARGE}        200
${STEPPER_BIT}                 0x10000

# AGC_RSSIABSTHR holds RSSIHIGHTHRSH in bits 7:0 and RSSILOWTHRSH in bits 15:8.
${RSSIABSTHR_LOW_SHIFT}        8
${RAC_FORCESTATE_RXSEARCH}     0x2

*** Keywords ***
Configure LPW Model
    # All models share the CTRL1 offset; xG22 and xG24 also share the AGC and RAC base addresses.
    # The xG22 AGC has no CCANODETIF and no RSSIHIGH / RSSILOW thresholds, so the tests that need
    # them skip on it. The xG24 model has the RSSISTEPTHR register but does not implement the step
    # detection yet. xG301 has the xG24 AGC layout at a different base address.
    # The xG301 model only updates the sequencer interrupt lines while the sequencer runs.
    Set Suite Variable         ${AGC_BLOCK_ADDRESS}         0xB800C000
    Set Suite Variable         ${RAC_BLOCK_ADDRESS}         0xB8020000
    IF  '${LPW_MODEL}' == 'xg22'
        Set Suite Variable     ${PLATFORM_FILE}             platforms/boards/silabs/brd4182a.repl
        Set Suite Variable     ${AGC_IF_REG}                0x0044
        Set Suite Variable     ${AGC_CMD_REG}               0x004C
        Set Suite Variable     ${AGC_RSSISTEPTHR_REG}       0x003C
        Set Suite Variable     ${HAS_RSSI_STEP_DETECTION}   ${True}
        Set Suite Variable     ${HAS_SHORT_RSSI_STEP}       ${False}
        Set Suite Variable     ${HAS_CCA_NOT_DETECTED}      ${False}
        Set Suite Variable     ${HAS_RSSI_ABSOLUTE_THRESHOLDS}  ${False}
    ELSE IF  '${LPW_MODEL}' == 'xg24'
        Set Suite Variable     ${PLATFORM_FILE}             platforms/boards/silabs/brd4186c.repl
        Set Suite Variable     ${AGC_IF_REG}                0x0048
        Set Suite Variable     ${AGC_CMD_REG}               0x0050
        Set Suite Variable     ${AGC_RSSIABSTHR_REG}        0x00C8
        Set Suite Variable     ${AGC_RSSISTEPTHR_REG}       0x0040
        Set Suite Variable     ${HAS_RSSI_STEP_DETECTION}   ${False}
        Set Suite Variable     ${HAS_SHORT_RSSI_STEP}       ${False}
        Set Suite Variable     ${HAS_CCA_NOT_DETECTED}      ${True}
        Set Suite Variable     ${HAS_RSSI_ABSOLUTE_THRESHOLDS}  ${True}
    ELSE IF  '${LPW_MODEL}' == 'xg301'
        Set Suite Variable  ${PLATFORM_FILE}             platforms/boards/silabs/brd1019a.repl
        Set Suite Variable  ${SEQ_IRQ_NEEDS_RUNNING_SEQUENCER}  ${True}
        Set Suite Variable     ${AGC_BLOCK_ADDRESS}         0xA020C000
        Set Suite Variable     ${RAC_BLOCK_ADDRESS}         0xA0220000
        Set Suite Variable     ${AGC_IF_REG}                0x0048
        Set Suite Variable     ${AGC_CMD_REG}               0x0050
        Set Suite Variable     ${AGC_RSSIABSTHR_REG}        0x00C8
        Set Suite Variable     ${AGC_RSSISTEPTHR_REG}       0x0040
        Set Suite Variable     ${AGC_IEN_REG}               0x004C
        Set Suite Variable     ${AGC_SEQIF_REG}             0x00C0
        Set Suite Variable     ${AGC_SEQIEN_REG}            0x00C4
        Set Suite Variable     ${AGC_MIRRORIF_REG}          0x00BC
        Set Suite Variable     ${HAS_RSSI_STEP_DETECTION}   ${True}
        Set Suite Variable     ${HAS_SHORT_RSSI_STEP}       ${True}
        Set Suite Variable     ${HAS_CCA_NOT_DETECTED}      ${True}
        Set Suite Variable     ${HAS_RSSI_ABSOLUTE_THRESHOLDS}  ${True}
    ELSE
        Fail                   Unsupported LPW_MODEL: ${LPW_MODEL}
    END
    Set Suite Variable         ${AGC_CTRL1_REG}             0x0024
    Set Suite Variable         ${RAC_FORCESTATE_REG}        0x0018

Create Machine
    Configure LPW Model
    Reset Emulation
    Execute Command             mach create "test"
    Execute Command             machine LoadPlatformDescription @${PLATFORM_FILE}
    Execute Command             cpu IsHalted true
    # The forced level is static state of the interference queue, so a test must not inherit it.
    Set Channel Busy            ${False}
    Force Rx Search

Read Agc Register
    [Arguments]  ${offset}
    ${addr}=                    Evaluate  ${AGC_BLOCK_ADDRESS} + ${offset}
    ${value}=                   Execute Command  sysbus ReadDoubleWord ${addr}
    RETURN                      ${value}

Write Agc Register
    [Arguments]  ${offset}  ${value}
    ${addr}=                    Evaluate  ${AGC_BLOCK_ADDRESS} + ${offset}
    Execute Command             sysbus WriteDoubleWord ${addr} ${value}

Force Rx Search
    ${addr}=                    Evaluate  ${RAC_BLOCK_ADDRESS} + ${RAC_FORCESTATE_REG}
    Execute Command             sysbus WriteDoubleWord ${addr} ${RAC_FORCESTATE_RXSEARCH}

Set Cca Threshold
    [Documentation]    Program CCATHRSH with a signed threshold in dB, leaving the rest of AGC_CTRL1 alone.
    [Arguments]  ${dbm}
    ${current}=                 Read Agc Register  ${AGC_CTRL1_REG}
    ${value}=                   Evaluate  (int(${current}) & ~${AGC_CTRL1_CCATHRSH_MASK}) | (${dbm} & ${AGC_CTRL1_CCATHRSH_MASK})
    Write Agc Register          ${AGC_CTRL1_REG}  ${value}

Set Rssi Thresholds
    [Documentation]    Program RSSIHIGHTHRSH and RSSILOWTHRSH with signed thresholds in dB.
    [Arguments]  ${high_dbm}  ${low_dbm}
    ${value}=                   Evaluate  (${high_dbm} & 0xFF) | ((${low_dbm} & 0xFF) << ${RSSIABSTHR_LOW_SHIFT})
    Write Agc Register          ${AGC_RSSIABSTHR_REG}  ${value}

Measure Rssi
    [Documentation]    Run one RSSI measurement and leave its interrupt flags in AGC_IF.
    Write Agc Register          ${AGC_IF_REG}  ${AGC_IF_ALL_CLEARED}
    Write Agc Register          ${AGC_CMD_REG}  ${AGC_CMD_RSSISTART}
    Execute Command             emulation RunFor "${RSSI_MEASURE_TIME}"

Skip Unless Rssi Absolute Thresholds
    Skip If                     not ${HAS_RSSI_ABSOLUTE_THRESHOLDS}  ${LPW_MODEL} has no RSSIHIGHTHRSH / RSSILOWTHRSH

Cca Not Detected Flag Should Be
    [Documentation]    CCANODETIF is only there on the models that have it; the others have nothing to check.
    [Arguments]  ${expected}
    IF  ${HAS_CCA_NOT_DETECTED}
        IF  ${expected}
            Agc Interrupt Flags Should Be Set  ${AGC_IF_CCANODET}
        ELSE
            Agc Interrupt Flags Should Be Clear  ${AGC_IF_CCANODET}
        END
    END

Skip Unless Rssi Step Detection
    Skip If                     not ${HAS_RSSI_STEP_DETECTION}  ${LPW_MODEL} does not implement the RSSI step detection

Skip Unless Short Rssi Step Detection
    Skip If                     not ${HAS_SHORT_RSSI_STEP}  ${LPW_MODEL} has no SHORTRSSIPOSSTEP flags

Set Channel Busy
    [Documentation]    Make the interference queue report a busy (+20 dBm) or clear (-120 dBm) channel to
    ...                the next RSSI sample. Nothing is sampled until the next measurement.
    [Arguments]  ${busy}
    Execute Python              from Antmicro.Renode.Peripherals.Wireless import InterferenceQueue
    Execute Python              InterferenceQueue.ForceBusyRssi = ${busy}

Set Rssi Step Thresholds
    [Documentation]    Program POSSTEPTHR (7:0) and NEGSTEPTHR (15:8), unsigned dB, and optionally STEPPER.
    [Arguments]  ${positive}  ${negative}  ${stepper}=${False}
    ${value}=                   Evaluate  (${positive} & 0xFF) | ((${negative} & 0xFF) << 8)
    IF  ${stepper}
        ${value}=               Evaluate  ${value} | ${STEPPER_BIT}
    END
    Write Agc Register          ${AGC_RSSISTEPTHR_REG}  ${value}

Agc Interrupt Flags Should Be Set
    [Arguments]  ${mask}
    ${flags}=                   Read Agc Register  ${AGC_IF_REG}
    ${masked}=                  Evaluate  int(${flags}) & int(${mask})
    Should Be Equal As Integers  ${masked}  ${mask}

Agc Interrupt Flags Should Be Clear
    [Arguments]  ${mask}
    ${flags}=                   Read Agc Register  ${AGC_IF_REG}
    ${masked}=                  Evaluate  int(${flags}) & int(${mask})
    Should Be Equal As Integers  ${masked}  0

*** Test Cases ***
Agc Reports Cca When Rssi Is Below A Negative Threshold
    [Documentation]    -70 is below -60. As an unsigned value -60 is 196, which would give the same answer,
    ...                so this only guards the signed case against a regression in the other direction.
    Create Machine
    Set Cca Threshold           -60

    Measure Rssi

    Agc Interrupt Flags Should Be Set  ${AGC_IF_CCA}
    Cca Not Detected Flag Should Be  ${False}

Agc Does Not Report Cca When Rssi Is Above A Negative Threshold
    [Documentation]    -70 is not below -80. Read as unsigned, -80 is 176 and the channel would be reported clear.
    Create Machine
    Set Cca Threshold           -80

    Measure Rssi

    Agc Interrupt Flags Should Be Clear  ${AGC_IF_CCA}
    Cca Not Detected Flag Should Be  ${True}

Agc Reports Cca When Rssi Is Below A Positive Threshold
    Create Machine
    Set Cca Threshold           10

    Measure Rssi

    Agc Interrupt Flags Should Be Set  ${AGC_IF_CCA}
    Cca Not Detected Flag Should Be  ${False}

Agc Raises Rssi High When Rssi Is Above A Negative Threshold
    [Documentation]    -70 is above -80. Read as unsigned, -80 is 176 and RSSIHIGH would never be raised.
    ...                RSSILOW is parked at -128 so that it cannot be the one that fires.
    Skip Unless Rssi Absolute Thresholds
    Create Machine
    Set Rssi Thresholds         -80  -128

    Measure Rssi

    Agc Interrupt Flags Should Be Set  ${AGC_IF_RSSIHIGH}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSILOW}

Agc Does Not Raise Rssi High When Rssi Is Below A Negative Threshold
    Skip Unless Rssi Absolute Thresholds
    Create Machine
    Set Rssi Thresholds         -60  -128

    Measure Rssi

    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIHIGH}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSILOW}

Agc Raises Rssi Low When Rssi Is Below A Negative Threshold
    [Documentation]    -70 is below -60. RSSIHIGH is parked at +127 so that it cannot take precedence.
    Skip Unless Rssi Absolute Thresholds
    Create Machine
    Set Rssi Thresholds         127  -60

    Measure Rssi

    Agc Interrupt Flags Should Be Set  ${AGC_IF_RSSILOW}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIHIGH}

Agc Does Not Raise Rssi Low When Rssi Is Above A Negative Threshold
    [Documentation]    -70 is not below -80. Read as unsigned, -80 is 176 and RSSILOW would be raised.
    Skip Unless Rssi Absolute Thresholds
    Create Machine
    Set Rssi Thresholds         127  -80

    Measure Rssi

    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSILOW}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIHIGH}

Agc Raises No Rssi Step On A Steady Signal
    [Documentation]    Both step thresholds reset to 0 and the channel does not change, so no sample is a
    ...                step from the previous one, however many measurements are taken.
    Skip Unless Rssi Step Detection
    Create Machine

    Measure Rssi
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIPOSSTEP}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSINEGSTEP}

    Measure Rssi
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIPOSSTEP}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSINEGSTEP}

Agc Raises No Rssi Step Against The Invalid Rssi Before The First Measurement
    [Documentation]    RSSI is -128 until the first measurement completes, which entering RX search does.
    ...                That value is not a signal level, so the first valid sample is not a step.
    Skip Unless Rssi Step Detection
    Create Machine

    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIPOSSTEP}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSINEGSTEP}

Agc Raises Rssi Valid Only For The First Measurement
    [Documentation]    Entering RX search takes the first measurement, which is the one that makes RSSI valid.
    ...                Firmware clears the flag after it, so later measurements must not raise it again.
    Create Machine

    Measure Rssi
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIVALID}

    Measure Rssi
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIVALID}

Agc Raises A Positive Rssi Step When The Rssi Rises Above The Threshold
    Skip Unless Rssi Step Detection
    Create Machine
    Set Rssi Step Thresholds    ${STEP_THRESHOLD_SMALL}  ${STEP_THRESHOLD_SMALL}
    Measure Rssi
    Set Channel Busy            ${True}

    Measure Rssi

    Agc Interrupt Flags Should Be Set  ${AGC_IF_RSSIPOSSTEP}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSINEGSTEP}

Agc Does Not Raise A Positive Rssi Step Below A Large Threshold
    [Documentation]    The threshold is a dB difference: 200 is larger than the 140 dB step. Read as signed
    ...                it would be -56 and every rise would be reported.
    Skip Unless Rssi Step Detection
    Create Machine
    Set Rssi Step Thresholds    ${STEP_THRESHOLD_LARGE}  ${STEP_THRESHOLD_LARGE}
    Measure Rssi
    Set Channel Busy            ${True}

    Measure Rssi

    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIPOSSTEP}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSINEGSTEP}

Agc Raises A Negative Rssi Step When The Rssi Falls Below The Threshold
    Skip Unless Rssi Step Detection
    Create Machine
    Set Rssi Step Thresholds    ${STEP_THRESHOLD_SMALL}  ${STEP_THRESHOLD_SMALL}
    Set Channel Busy            ${True}
    Measure Rssi
    Set Channel Busy            ${False}

    Measure Rssi

    Agc Interrupt Flags Should Be Set  ${AGC_IF_RSSINEGSTEP}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIPOSSTEP}

Agc Does Not Raise A Negative Rssi Step Above A Large Threshold
    [Documentation]    Same as the positive case: the threshold is unsigned, so 200 is larger than the step.
    Skip Unless Rssi Step Detection
    Create Machine
    Set Rssi Step Thresholds    ${STEP_THRESHOLD_LARGE}  ${STEP_THRESHOLD_LARGE}
    Set Channel Busy            ${True}
    Measure Rssi
    Set Channel Busy            ${False}

    Measure Rssi

    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSINEGSTEP}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIPOSSTEP}

Agc Compares Each Sample With The Previous One When Stepper Is Clear
    [Documentation]    The third sample is as busy as the second, so there is no step between them even
    ...                though it differs from the first.
    Skip Unless Rssi Step Detection
    Create Machine
    Set Rssi Step Thresholds    ${STEP_THRESHOLD_SMALL}  ${STEP_THRESHOLD_SMALL}
    Measure Rssi
    Set Channel Busy            ${True}
    Measure Rssi

    Measure Rssi

    Agc Interrupt Flags Should Be Clear  ${AGC_IF_RSSIPOSSTEP}

Agc Compares A Sample With The One Before The Previous One When Stepper Is Set
    [Documentation]    STEPPER measures the step between window N and N+2, so the third sample is compared
    ...                with the first, a clear one, and is a step.
    Skip Unless Rssi Step Detection
    Create Machine
    Set Rssi Step Thresholds    ${STEP_THRESHOLD_SMALL}  ${STEP_THRESHOLD_SMALL}  stepper=${True}
    Measure Rssi
    Set Channel Busy            ${True}
    Measure Rssi

    Measure Rssi

    Agc Interrupt Flags Should Be Set  ${AGC_IF_RSSIPOSSTEP}

Agc Short Rssi Step Flag Is Read Write
    [Documentation]    The book lists SHORTRSSIPOSSTEPIF as RW, so software can set and clear it. The model has
    ...                no short-term sampler yet, so nothing sets it by itself.
    Skip Unless Short Rssi Step Detection
    Create Machine

    Write Agc Register          ${AGC_IF_REG}  ${AGC_IF_SHORTRSSIPOSSTEP}
    Agc Interrupt Flags Should Be Set  ${AGC_IF_SHORTRSSIPOSSTEP}

    Write Agc Register          ${AGC_IF_REG}  ${AGC_IF_ALL_CLEARED}
    Agc Interrupt Flags Should Be Clear  ${AGC_IF_SHORTRSSIPOSSTEP}

Agc Short Rssi Step Raises Irq When Enabled
    Skip Unless Short Rssi Step Detection
    Create Machine

    Write Agc Register          ${AGC_IEN_REG}  ${AGC_IF_SHORTRSSIPOSSTEP}
    Write Agc Register          ${AGC_IF_REG}  ${AGC_IF_SHORTRSSIPOSSTEP}

    Assert IRQ Is Set           radio  AutomaticGainControlIRQ

Agc Short Rssi Step Does Not Raise Irq When Disabled
    Skip Unless Short Rssi Step Detection
    Create Machine

    Write Agc Register          ${AGC_IF_REG}  ${AGC_IF_SHORTRSSIPOSSTEP}

    Assert IRQ Is Unset         radio  AutomaticGainControlIRQ

Agc Short Rssi Step Raises Sequencer Irq When Enabled
    [Documentation]    The sequencer is halted after reset. The xG301 model only evaluates the sequencer
    ...                interrupt lines while the sequencer runs, so there the line stays low and only the
    ...                SEQIF/SEQIEN readback is checked.
    Skip Unless Short Rssi Step Detection
    Create Machine

    Write Agc Register          ${AGC_SEQIEN_REG}  ${AGC_IF_SHORTRSSIPOSSTEP}
    Write Agc Register          ${AGC_SEQIF_REG}  ${AGC_IF_SHORTRSSIPOSSTEP}
    ${seqif}=                   Read Agc Register  ${AGC_SEQIF_REG}
    Should Be Equal As Integers  ${seqif}  ${AGC_IF_SHORTRSSIPOSSTEP}

    IF  ${SEQ_IRQ_NEEDS_RUNNING_SEQUENCER}
        Assert IRQ Is Unset     radio  SeqAutomaticGainControlIRQ
    ELSE
        Assert IRQ Is Set       radio  SeqAutomaticGainControlIRQ
    END

Agc Short Rssi Step Is Mirrored In Mirror Interrupt Flags
    Skip Unless Short Rssi Step Detection
    Create Machine

    Write Agc Register          ${AGC_IF_REG}  ${AGC_IF_SHORTRSSIPOSSTEP}
    ${mirror}=                  Read Agc Register  ${AGC_MIRRORIF_REG}
    ${masked}=                  Evaluate  int(${mirror}) & int(${AGC_MIRRORIF_SHORTRSSIPOSSTEP})
    Should Be Equal As Integers  ${masked}  ${AGC_MIRRORIF_SHORTRSSIPOSSTEP}
