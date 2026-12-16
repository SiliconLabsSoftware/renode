*** Settings ***
Resource                    ${RENODEKEYWORDS}
# Renode's Setup imports the remote library. Replacing it drops Open Log File,
# Execute Command, and Reset Emulation.
Suite Setup                 Run Keywords    Setup    AND    Select PRS Platforms

*** Comments ***
Tests of the PRS (Peripheral Reflex System) models. Every test runs once per model: SiLabs_PRS_1
on the xG22, SiLabs_PRS_3 on the xG24, SiLabs_PRS_6 on the xG26, SiLabs_PRS_9 on the xG301. The PRS_VERSION variable selects which
of them to run.

The tests are grouped by feature. Add new PRS tests here and run them on both platforms: a
templated test takes its models from @{PRS_VERSIONS}, see the test cases section.

= PRS asynchronous channels to LDMA synchronization triggers =
PRS asynchronous channel n drives SYNCTRIG[n] of the LDMA, for the first eight channels. SYNCHWEN
selects the bits that PRS may set or clear, and SYNCHWSEL selects whether the rising or the falling
edge does it. A channel whose producer goes away drops to low, which is a falling edge for the LDMA.

Most tests drive the level of a channel directly with OnAsyncLevelReceived, so they cover the PRS to
LDMA path on its own, without a producer peripheral. The software tests write ASYNC_SWLEVEL, which holds
a channel at a level, and ASYNC_SWPULSE, which is XOR'ed with the channel level for one cycle, so it is a
high pulse on a low channel and a low pulse on a high channel.

The producer events (SYSRTC compare, HFXO status and PROTIMER capture compare) are not modelled as
levels. They trigger the PRS consumers but do not drive the LDMA SYNCTRIG, so they are not tested here.

= MODEM antenna select to LDMA synchronization triggers =
PRS routing of the MODEM antenna select outputs (MODEML ANT0 and ANT1) to the LDMA hardware
synchronization triggers, as used by the RX channel switching chain on the xG24 and xG26. These tests
run on PRS 3 and 6 only, the models with the MODEML producer. ANT0 and ANT1 are complementary: exactly
one antenna is selected at a time, and antenna 0 is selected out of reset.

*** Variables ***
# The PRS_VERSION variable selects the model under test: 1 (xG22), 3 (xG24), 6 (xG26), 9 (xG301) or all. Pass it from the command line to run a single model:
# renode-test --variable PRS_VERSION:6 tests/peripherals/SiLabs/PRS.robot
${PRS_VERSION}                  all
@{ALL_PRS_VERSIONS}             1  3  6  9  10  13

# The control register of asynchronous channel 3 and the software pulse register are at the same
# offset on every PRS version
${PRS_ASYNC_CH3_CTRL}           0x24
${PRS_ASYNC_SWPULSE}            0x8
${PRS_ASYNC_SWLEVEL}            0xC

# SOURCESEL in bits 14:8, SIGSEL in bits 2:0. SOURCESEL 0 is no producer.
${PRS_NONE}                     0x00000000
# SOURCESEL MODEML (xG24 and xG26) with SIGSEL ANT0 or ANT1
${PRS_MODEML_ANT0}              0x00002901
${PRS_MODEML_ANT1}              0x00002902
@{MODEML_VERSIONS}              3  6

${CHANNEL_3}                    3
${CHANNEL_9}                    9

# PRS channel 3 sets SYNCTRIG[3] on a rising edge and clears it on a falling edge
${SYNC_TRIG_3}                  0x8
${HW_SET_CLEAR_EN_3}            0x00080008
${HW_SET_EN_3}                  0x00000008
${HW_CLEAR_ON_FALL}             0x00080000
${HW_SET_ON_FALL_CLEAR_ON_RISE}  0x00000008

*** Keywords ***
Select PRS Platforms
    IF  '${PRS_VERSION}' == 'all'
        @{versions}=            Copy List  ${ALL_PRS_VERSIONS}
    ELSE
        List Should Contain Value  ${ALL_PRS_VERSIONS}  ${PRS_VERSION}  Unsupported PRS_VERSION: ${PRS_VERSION}
        @{versions}=            Create List  ${PRS_VERSION}
    END
    Set Suite Variable          @{PRS_VERSIONS}  @{versions}
    @{modeml}=                  Create List
    FOR  ${version}  IN  @{versions}
        IF  $version in $MODEML_VERSIONS
            Append To List      ${modeml}  ${version}
        END
    END
    Set Suite Variable          @{MODEML_PRS_VERSIONS}  @{modeml}

Configure Version
    #the platform that hosts the PRS version, the PRS and LDMA base addresses on it, and the LDMA
    #synchronization registers, whose offsets depend on the LDMA IP version
    [Arguments]                 ${version}
    IF  '${version}' == '1'
        #xG22, SiLabs_LDMA_0_1
        Set Suite Variable      ${PLATFORM}  platforms/boards/silabs/brd4182a.repl
        Set Suite Variable      ${PRS_BASE}  0x40038000
        Set Suite Variable      ${LDMA_BASE}  0x40040000
        Set Suite Variable      ${LDMA_SYNCSWCLR}  0x14
        Set Suite Variable      ${LDMA_SYNCHWEN}  0x18
        Set Suite Variable      ${LDMA_SYNCHWSEL}  0x1C
        Set Suite Variable      ${LDMA_SYNCSTATUS}  0x20
    ELSE IF  '${version}' == '3' or '${version}' == '6'
        #xG24 and xG26, SiLabs_LDMA_0_3
        ${board}=               Set Variable If  '${version}' == '3'  brd4186c  brd4116a
        Set Suite Variable      ${PLATFORM}  platforms/boards/silabs/${board}.repl
        Set Suite Variable      ${PRS_BASE}  0x40038000
        Set Suite Variable      ${LDMA_BASE}  0x40040000
        Set Suite Variable      ${LDMA_SYNCSWCLR}  0x14
        Set Suite Variable      ${LDMA_SYNCHWEN}  0x18
        Set Suite Variable      ${LDMA_SYNCHWSEL}  0x1C
        Set Suite Variable      ${LDMA_SYNCSTATUS}  0x20
    ELSE IF  '${version}' == '9'
        #xG301, SiLabs_LDMA_3_3
        Set Suite Variable      ${PLATFORM}  platforms/boards/silabs/brd1019a.repl
        Set Suite Variable      ${PRS_BASE}  0x40838000
        Set Suite Variable      ${LDMA_BASE}  0x40814000
        Set Suite Variable      ${LDMA_SYNCSWCLR}  0x18
        Set Suite Variable      ${LDMA_SYNCHWEN}  0x1C
        Set Suite Variable      ${LDMA_SYNCHWSEL}  0x20
        Set Suite Variable      ${LDMA_SYNCSTATUS}  0x24
    ELSE
        Fail                    Unsupported PRS version: ${version}
    END

Create Machine
    [Arguments]                 ${version}
    Set Suite Variable          ${LDMA_CLOCK_ENABLE_REG}  ${EMPTY}
    Configure Version           ${version}
    Reset Emulation
    Execute Command             mach create "test"
    Execute Command             machine LoadPlatformDescription @${PLATFORM}
    Enable LDMA Clock

Enable LDMA Clock
    #the CMU gates the LDMA clock, and the model rejects accesses while it is off. CLKEN0 bit 0 is LDMA
    IF  '${LDMA_CLOCK_ENABLE_REG}' != ''
        Execute Command         sysbus WriteDoubleWord ${LDMA_CLOCK_ENABLE_REG} 0x1
    END

Write PRS
    [Arguments]                 ${offset}  ${value}
    Execute Command             sysbus WriteDoubleWord ${{hex(${PRS_BASE} + ${offset})}} ${value}

Write LDMA
    [Arguments]                 ${offset}  ${value}
    Execute Command             sysbus WriteDoubleWord ${{hex(${LDMA_BASE} + ${offset})}} ${value}

Sync Trigger Should Be
    [Arguments]                 ${expected}
    ${value}=                   Execute Command  sysbus ReadDoubleWord ${{hex(${LDMA_BASE} + ${LDMA_SYNCSTATUS})}}
    Should Be Equal As Integers  ${value}  ${expected}

Set Channel Level
    [Arguments]                 ${channel}  ${level}
    Execute Command             sysbus.prs OnAsyncLevelReceived ${channel} ${level}

Pulse Channel
    #a software pulse is XOR'ed with the channel level for one cycle
    [Arguments]                 ${channel}
    Write PRS                   ${PRS_ASYNC_SWPULSE}  ${{hex(1 << ${channel})}}

Hold Channel
    #SWLEVEL holds the channel at the level it is programmed to, 0x0 releases it
    [Arguments]                 ${levels}
    Write PRS                   ${PRS_ASYNC_SWLEVEL}  ${levels}

Channel Level Sets And Clears The Trigger
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_CLEAR_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_CLEAR_ON_FALL}
    Sync Trigger Should Be      0x0
    Set Channel Level           ${CHANNEL_3}  true
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    Set Channel Level           ${CHANNEL_3}  false
    Sync Trigger Should Be      0x0
    #the channel can go high again
    Set Channel Level           ${CHANNEL_3}  true
    Sync Trigger Should Be      ${SYNC_TRIG_3}

Repeated Level Is Not An Edge
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_CLEAR_ON_FALL}
    Set Channel Level           ${CHANNEL_3}  true
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    #software clears the trigger. The channel is still high, so signalling the same level is not an
    #edge and must not set the trigger again
    Write LDMA                  ${LDMA_SYNCSWCLR}  ${SYNC_TRIG_3}
    Sync Trigger Should Be      0x0
    Set Channel Level           ${CHANNEL_3}  true
    Sync Trigger Should Be      0x0
    #a real edge after dropping the channel does set it
    Set Channel Level           ${CHANNEL_3}  false
    Set Channel Level           ${CHANNEL_3}  true
    Sync Trigger Should Be      ${SYNC_TRIG_3}

Falling Edge Can Set The Trigger
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_CLEAR_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_SET_ON_FALL_CLEAR_ON_RISE}
    #the rising edge on the channel now clears the trigger
    Set Channel Level           ${CHANNEL_3}  true
    Sync Trigger Should Be      0x0
    Set Channel Level           ${CHANNEL_3}  false
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    Set Channel Level           ${CHANNEL_3}  true
    Sync Trigger Should Be      0x0

Removing The Producer Drops The Channel
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_CLEAR_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_CLEAR_ON_FALL}
    Set Channel Level           ${CHANNEL_3}  true
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    #a channel without a producer is low, which is a falling edge for the LDMA
    Write PRS                   ${PRS_ASYNC_CH3_CTRL}  ${PRS_NONE}
    Sync Trigger Should Be      0x0

Hardware Trigger Is Ignored Without SYNCHWEN
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_CLEAR_ON_FALL}
    Set Channel Level           ${CHANNEL_3}  true
    Sync Trigger Should Be      0x0
    Set Channel Level           ${CHANNEL_3}  false
    Sync Trigger Should Be      0x0

Only The First Eight Channels Drive The LDMA
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  0x00FF00FF
    Write LDMA                  ${LDMA_SYNCHWSEL}  0x0
    #PRS has sixteen asynchronous channels, but only SYNCTRIG[7:0] exist
    Set Channel Level           ${CHANNEL_9}  true
    Sync Trigger Should Be      0x0

Pulse Sets The Trigger On The Rising Edge
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  0x0
    Pulse Channel               ${CHANNEL_3}
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    #the channel is low again, so the next pulse is a new edge
    Write LDMA                  ${LDMA_SYNCSWCLR}  ${SYNC_TRIG_3}
    Sync Trigger Should Be      0x0
    Pulse Channel               ${CHANNEL_3}
    Sync Trigger Should Be      ${SYNC_TRIG_3}

Pulse Sets The Trigger On The Falling Edge
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_SET_ON_FALL_CLEAR_ON_RISE}
    #the pulse ends with a falling edge, which is the one that sets the trigger
    Pulse Channel               ${CHANNEL_3}
    Sync Trigger Should Be      ${SYNC_TRIG_3}

Pulse Reaches Both Edges
    [Arguments]                 ${version}
    Create Machine              ${version}
    #the rising edge sets the trigger and the falling edge of the same pulse clears it
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_CLEAR_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_CLEAR_ON_FALL}
    Pulse Channel               ${CHANNEL_3}
    Sync Trigger Should Be      0x0
    #with only the rising edge enabled the trigger stays set
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_EN_3}
    Pulse Channel               ${CHANNEL_3}
    Sync Trigger Should Be      ${SYNC_TRIG_3}

Software Level Drives The Channel
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_CLEAR_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_CLEAR_ON_FALL}
    Hold Channel                ${SYNC_TRIG_3}
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    Hold Channel                0x0
    Sync Trigger Should Be      0x0

Pulse On A High Channel Is A Low Pulse
    [Arguments]                 ${version}
    Create Machine              ${version}
    #only the falling edge sets the trigger
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_SET_ON_FALL_CLEAR_ON_RISE}
    Hold Channel                ${SYNC_TRIG_3}
    Sync Trigger Should Be      0x0
    #the pulse inverts the high channel, so it goes low and then high again
    Pulse Channel               ${CHANNEL_3}
    Sync Trigger Should Be      ${SYNC_TRIG_3}

Removing The Producer Keeps The Software Level
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_CLEAR_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_CLEAR_ON_FALL}
    Hold Channel                ${SYNC_TRIG_3}
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    #a channel without a producer follows SWLEVEL, which is high, so there is no falling edge
    Write PRS                   ${PRS_ASYNC_CH3_CTRL}  ${PRS_NONE}
    Sync Trigger Should Be      ${SYNC_TRIG_3}

Select Antenna
    [Arguments]                 ${antenna}
    Execute Command             sysbus.radio MODEM_SelectAntenna ${antenna}

Antenna Select Follows Rise And Fall
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_CLEAR_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_CLEAR_ON_FALL}
    #antenna 0 is selected out of reset, so routing ANT0 raises the channel straight away
    Write PRS                   ${PRS_ASYNC_CH3_CTRL}  ${PRS_MODEML_ANT0}
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    #selecting antenna 1 drops ANT0, and selecting antenna 0 again raises it
    Select Antenna              1
    Sync Trigger Should Be      0x0
    Select Antenna              0
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    #selecting the same antenna again is not an edge
    Select Antenna              0
    Sync Trigger Should Be      ${SYNC_TRIG_3}

Antenna 1 Is The Complement Of Antenna 0
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_CLEAR_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_CLEAR_ON_FALL}
    #ANT1 starts low because antenna 0 is selected
    Write PRS                   ${PRS_ASYNC_CH3_CTRL}  ${PRS_MODEML_ANT1}
    Sync Trigger Should Be      0x0
    Select Antenna              1
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    Select Antenna              0
    Sync Trigger Should Be      0x0

Removing The Antenna Producer Stops Following The Antenna
    [Arguments]                 ${version}
    Create Machine              ${version}
    Write LDMA                  ${LDMA_SYNCHWEN}  ${HW_SET_CLEAR_EN_3}
    Write LDMA                  ${LDMA_SYNCHWSEL}  ${HW_CLEAR_ON_FALL}
    Write PRS                   ${PRS_ASYNC_CH3_CTRL}  ${PRS_MODEML_ANT0}
    Sync Trigger Should Be      ${SYNC_TRIG_3}
    #a channel without a producer falls back to SWLEVEL, which is low, so the LDMA sees a falling edge
    Write PRS                   ${PRS_ASYNC_CH3_CTRL}  ${PRS_NONE}
    Sync Trigger Should Be      0x0
    #and it no longer follows the antenna
    Select Antenna              1
    Select Antenna              0
    Sync Trigger Should Be      0x0

*** Test Cases ***
Should Set And Clear LDMA Sync Trigger From Channel Level
    [Template]                  Channel Level Sets And Clears The Trigger
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Not Treat A Repeated Level As An Edge
    [Template]                  Repeated Level Is Not An Edge
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Honour The Falling Edge Selection
    [Template]                  Falling Edge Can Set The Trigger
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Drop The Trigger When The Producer Is Removed
    [Template]                  Removing The Producer Drops The Channel
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Ignore PRS Without SYNCHWEN
    [Template]                  Hardware Trigger Is Ignored Without SYNCHWEN
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Only Drive The LDMA From The First Eight Channels
    [Template]                  Only The First Eight Channels Drive The LDMA
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Set The Trigger From A Pulse On The Rising Edge
    [Template]                  Pulse Sets The Trigger On The Rising Edge
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Set The Trigger From A Pulse On The Falling Edge
    [Template]                  Pulse Sets The Trigger On The Falling Edge
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Deliver Both Edges Of A Pulse To The LDMA
    [Template]                  Pulse Reaches Both Edges
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Follow The Software Level
    [Template]                  Software Level Drives The Channel
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Invert A High Channel With A Software Pulse
    [Template]                  Pulse On A High Channel Is A Low Pulse
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Keep The Software Level When The Producer Is Removed
    [Template]                  Removing The Producer Keeps The Software Level
    FOR  ${version}  IN  @{PRS_VERSIONS}
        ${version}
    END

Should Set And Clear LDMA Sync Trigger From ANT0
    [Template]                  Antenna Select Follows Rise And Fall
    FOR  ${version}  IN  @{MODEML_PRS_VERSIONS}
        ${version}
    END

Should Drive LDMA Sync Trigger From ANT1 Complement
    [Template]                  Antenna 1 Is The Complement Of Antenna 0
    FOR  ${version}  IN  @{MODEML_PRS_VERSIONS}
        ${version}
    END

Should Stop Following The Antenna When The Producer Is Removed
    [Template]                  Removing The Antenna Producer Stops Following The Antenna
    FOR  ${version}  IN  @{MODEML_PRS_VERSIONS}
        ${version}
    END
