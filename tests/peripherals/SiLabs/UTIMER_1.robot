*** Settings ***
Resource                      ${RENODEKEYWORDS}

*** Variables ***
# 1 kHz timer clock, so every RunFor "0.001" is one counter tick.
${HFXO_FREQUENCY}                   1000

${UTIMER_EN}                        0x0004
${UTIMER_CFG}                       0x000C
${UTIMER_CMD}                       0x0010
${UTIMER_STATUS}                    0x0014
${UTIMER_IF}                        0x0018
${UTIMER_IEN}                       0x001C
${UTIMER_CNT}                       0x0024
${UTIMER_COMP0}                     0x002C
${UTIMER_COMP1}                     0x0034

${CFG_COMP0TOP}                     0x80000000
${CMD_START}                        0x1
${CMD_STOP}                         0x2
${STATUS_RUNNING}                   0x1

${IF_OF}                            0x01
${IF_COMP0}                         0x10
${IF_COMP1}                         0x20

*** Keywords ***
Create Machine
    Reset Emulation
    ${repl}=  Catenate              SEPARATOR=\n
    ...  """
    ...  utimer: Timers.SiLabs_UTIMER_1 @ sysbus <0x0, +0x4000>
    ...  cmu: Miscellaneous.SiLabs.SiLabs_CMU_1 @ sysbus <0x4000, +0x4000>
    ...  ${SPACE*4}hfxoFrequency: ${HFXO_FREQUENCY}
    ...  """
    Execute Command                 mach create "test"
    Execute Command                 machine LoadPlatformDescriptionFromString ${repl}

Write Register
    [Arguments]                     ${register}  ${value}
    Execute Command                 sysbus.utimer WriteDoubleWord ${register} ${value}

Register Should Be Equal
    [Arguments]                     ${register}  ${expected}
    ${value}=  Execute Command      sysbus.utimer ReadDoubleWord ${register}
    Should Be Equal As Integers     ${value}  ${expected}

Run Ticks
    [Arguments]                     ${ticks}
    ${seconds}=  Evaluate           ${ticks} / ${HFXO_FREQUENCY}
    Execute Command                 emulation RunFor "${seconds}"

# COMP0 is TOP in periodic mode. COMP0 and COMP1 are in timer ticks.
Configure And Start
    [Arguments]                     ${comp0}  ${comp1}  ${periodic}=True
    Write Register                  ${UTIMER_EN}  0x1
    IF  ${periodic}
        Write Register              ${UTIMER_CFG}  ${CFG_COMP0TOP}
    END
    Write Register                  ${UTIMER_COMP0}  ${comp0}
    Write Register                  ${UTIMER_COMP1}  ${comp1}
    Write Register                  ${UTIMER_CMD}  ${CMD_START}

Clear Flags
    Write Register                  ${UTIMER_IF}  0

Assert Flags
    [Arguments]                     ${expected}
    Register Should Be Equal        ${UTIMER_IF}  ${expected}

Assert Running
    [Arguments]                     ${expected}
    ${value}=  Execute Command      sysbus.utimer ReadDoubleWord ${UTIMER_STATUS}
    ${running}=  Evaluate           int($value.strip(), 0) & ${STATUS_RUNNING}
    Should Be Equal As Integers     ${running}  ${expected}

Assert IRQ
    [Arguments]                     ${state}
    ${irq}=  Execute Command        sysbus.utimer IRQ
    Should Contain                  ${irq}  GPIO: ${state}

*** Test Cases ***
Should Not Start While Disabled
    Create Machine
    # EN is clear, so START is ignored.
    Write Register                  ${UTIMER_COMP0}  10
    Write Register                  ${UTIMER_CMD}  ${CMD_START}
    Assert Running                  0
    Run Ticks                       20
    Assert Flags                    0

Should Set Compare 0 And Overflow At TOP In Periodic Mode
    Create Machine
    Configure And Start             comp0=10  comp1=0
    Assert Running                  1
    Run Ticks                       5
    Assert Flags                    0
    Run Ticks                       6
    # Reaching COMP0 as TOP is an overflow, and the counter keeps running.
    ${both}=  Evaluate              ${IF_OF} | ${IF_COMP0}
    Assert Flags                    ${both}
    Assert Running                  1
    Clear Flags
    Run Ticks                       10
    Assert Flags                    ${both}

Should Stop At Compare 0 In One Shot Mode
    Create Machine
    Configure And Start             comp0=10  comp1=0  periodic=False
    Run Ticks                       11
    Assert Flags                    ${IF_COMP0}
    Assert Running                  0
    Clear Flags
    Run Ticks                       20
    Assert Flags                    0

Should Set Compare 1 Before Compare 0
    Create Machine
    Configure And Start             comp0=10  comp1=4
    Run Ticks                       3
    Assert Flags                    0
    Run Ticks                       2
    Assert Flags                    ${IF_COMP1}
    Run Ticks                       6
    ${all}=  Evaluate               ${IF_OF} | ${IF_COMP0} | ${IF_COMP1}
    Assert Flags                    ${all}

Should Rearm Compare 1 On Every Period
    Create Machine
    Configure And Start             comp0=10  comp1=4
    Run Ticks                       11
    Clear Flags
    # COMP1 is relative to the counter wrapping to zero, so it is reached again at tick 14.
    Run Ticks                       2
    Assert Flags                    0
    Run Ticks                       2
    Assert Flags                    ${IF_COMP1}
    Clear Flags
    Run Ticks                       6
    ${top}=  Evaluate               ${IF_OF} | ${IF_COMP0}
    Assert Flags                    ${top}

Should Not Set Compare 1 Beyond Compare 0
    Create Machine
    Configure And Start             comp0=10  comp1=15
    Run Ticks                       30
    ${top}=  Evaluate               ${IF_OF} | ${IF_COMP0}
    Assert Flags                    ${top}

Should Not Set Compare 1 When It Is Zero
    Create Machine
    Configure And Start             comp0=10  comp1=0
    Run Ticks                       25
    ${top}=  Evaluate               ${IF_OF} | ${IF_COMP0}
    Assert Flags                    ${top}

Should Arm Compare 1 When Written While Running
    Create Machine
    Configure And Start             comp0=10  comp1=0
    Run Ticks                       2
    Write Register                  ${UTIMER_COMP1}  6
    Run Ticks                       3
    Assert Flags                    0
    Run Ticks                       2
    Assert Flags                    ${IF_COMP1}

Should Stop When Disabled
    Create Machine
    Configure And Start             comp0=10  comp1=4
    Run Ticks                       2
    Assert Running                  1
    Write Register                  ${UTIMER_EN}  0x0
    Assert Running                  0
    Run Ticks                       40
    # Neither COMP1 nor the top of the first period were reached by a stopped counter.
    Assert Flags                    0

Should Stop Compare 1 On Stop Command
    Create Machine
    Configure And Start             comp0=10  comp1=4
    Run Ticks                       2
    Write Register                  ${UTIMER_CMD}  ${CMD_STOP}
    Assert Running                  0
    Run Ticks                       40
    Assert Flags                    0

Should Not Run Compare 1 When Compare 0 Is Zero
    Create Machine
    Configure And Start             comp0=0  comp1=4
    Assert Running                  0
    Run Ticks                       20
    Assert Flags                    0

Should Stop Compare 1 When Compare 0 Is Cleared While Running
    Create Machine
    Configure And Start             comp0=10  comp1=6
    Run Ticks                       2
    Write Register                  ${UTIMER_COMP0}  0
    Assert Running                  0
    Run Ticks                       20
    Assert Flags                    0

Should Raise IRQ For Enabled Flags
    Create Machine
    Configure And Start             comp0=10  comp1=4
    Write Register                  ${UTIMER_IEN}  ${IF_COMP1}
    Assert IRQ                      unset
    Run Ticks                       5
    Assert IRQ                      set
    Clear Flags
    Assert IRQ                      unset
    # OF and COMP0 are not enabled, so the top of the period does not raise the IRQ.
    Run Ticks                       7
    Assert IRQ                      unset
