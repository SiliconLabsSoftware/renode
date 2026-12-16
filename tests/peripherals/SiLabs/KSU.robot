*** Settings ***
Resource                      ${RENODEKEYWORDS}

*** Comments ***
Register-level tests for the SiLabs Key Storage Unit models.

The KSU_VERSION variable selects the IP version under test, which is also the suffix of the model:
renode-test --variable KSU_VERSION:2 KSU.robot

There is no CPU and no CMU in the machine, so the registers are driven directly through the sysbus and
no clock gating is involved.

*** Variables ***
${KSU_VERSION}                 3

${KSU_BASE}                    0x40000000
${KSU}                         sysbus.ksu

${IPVERSION_REG}               0x0000
${EN_REG}                      0x0004
${INFO_REG}                    0x0018
${STATUS_REG}                  0x001C
${IRKIEN_REG}                  0x0020
${IRKIF_REG}                   0x0024
${CRYPTO0IEN_REG}              0x0028
${CRYPTO0IF_REG}               0x002C
${CRYPTO1IEN_REG}              0x0030
${CRYPTO1IF_REG}               0x0034
${MISC_REG}                    0x0048
${ROOTCTRL_REG}                0x0080
${ROOTBASEADDRMETADATA_REG}    0x008C

# The alias of a register is at +0x1000 for set, +0x2000 for clear and +0x3000 for toggle.
${SET_ALIAS}                   0x1000
${CLR_ALIAS}                   0x2000
${TGL_ALIAS}                   0x3000

*** Keywords ***
Configure Ksu Model
    [Documentation]    Set the expectations of the selected IP version. The mask variables are what is left of a
    ...                register after writing all ones to it.
    Set Suite Variable         ${KSU_CLASS}                 SiLabs_KSU_${KSU_VERSION}
    Set Suite Variable         ${EXPECTED_IPVERSION}        ${KSU_VERSION}
    IF  '${KSU_VERSION}' == '1'
        # Version 1: 5 IRK and 4 CRYPTOx interrupt bits, and a [31:2] metadata offset.
        Set Suite Variable     ${IRKINT_MASK}               0x1F
        Set Suite Variable     ${CRYPTOINT_MASK}            0xF
        Set Suite Variable     ${METADATA_MASK}             0xFFFFFFFC
    ELSE IF  '${KSU_VERSION}' == '2' or '${KSU_VERSION}' == '3'
        # Versions 2 and 3: the user error bit is added, and the metadata offset is [31:3].
        Set Suite Variable     ${IRKINT_MASK}               0x3F
        Set Suite Variable     ${CRYPTOINT_MASK}            0x1F
        Set Suite Variable     ${METADATA_MASK}             0xFFFFFFF8
    ELSE
        Fail                   Unsupported KSU_VERSION: ${KSU_VERSION}
    END

Create Machine
    Configure Ksu Model
    Reset Emulation
    Execute Command             mach create "test"
    Execute Command             machine LoadPlatformDescriptionFromString "ksu: Miscellaneous.SiLabs.${KSU_CLASS} @ sysbus ${KSU_BASE}"

Read Ksu Register
    [Arguments]  ${offset}
    ${value}=                   Execute Command  ${KSU} ReadDoubleWord ${offset}
    RETURN                      ${value}

Write Ksu Register
    [Arguments]  ${offset}  ${value}
    Execute Command             ${KSU} WriteDoubleWord ${offset} ${value}

Ksu Register Should Be
    [Arguments]  ${offset}  ${expected}
    ${value}=                   Read Ksu Register  ${offset}
    Should Be Equal As Integers  ${value}  ${expected}  msg=KSU register ${offset}

Add Key
    [Arguments]  ${slot}
    Execute Command             ${KSU} AddKey ${slot} [0x01, 0x02, 0x03, 0x04]

Remove Key
    [Arguments]  ${slot}
    Execute Command             ${KSU} RemoveKey ${slot}

Irq Should Be Set
    ${state}=                   Execute Command  ${KSU} IRQ
    Should Contain              ${state}  GPIO: set

Irq Should Be Unset
    ${state}=                   Execute Command  ${KSU} IRQ
    Should Contain              ${state}  GPIO: unset

*** Test Cases ***
Ksu Reports The Ip Version From The Header
    Create Machine

    Ksu Register Should Be      ${IPVERSION_REG}  ${EXPECTED_IPVERSION}

Ksu Registers Have Their Header Reset Values
    [Documentation]    ROOTCTRL has ECCEN and ECCWEN set, MISC.SWAP is 7, everything else is 0.
    Create Machine

    Ksu Register Should Be      ${ROOTCTRL_REG}  0x6
    Ksu Register Should Be      ${MISC_REG}  0x7
    Ksu Register Should Be      ${EN_REG}  0x0
    Ksu Register Should Be      ${INFO_REG}  0x0
    Ksu Register Should Be      ${STATUS_REG}  0x0

Ksu Register Fields Are Masked To Their Header Width
    [Documentation]    Writing all ones leaves only the implemented bits: the IRK and CRYPTOx interrupt
    ...                bits and the metadata offset, which differ between version 1 and the later ones.
    ...                DISABLING (bit 1 of EN) is read only.
    Create Machine

    Write Ksu Register          ${IRKIF_REG}  0xFFFFFFFF
    Write Ksu Register          ${CRYPTO0IF_REG}  0xFFFFFFFF
    Write Ksu Register          ${CRYPTO1IF_REG}  0xFFFFFFFF
    Write Ksu Register          ${IRKIEN_REG}  0xFFFFFFFF
    Write Ksu Register          ${ROOTBASEADDRMETADATA_REG}  0xFFFFFFFF
    Write Ksu Register          ${EN_REG}  0xFFFFFFFF

    Ksu Register Should Be      ${IRKIF_REG}  ${IRKINT_MASK}
    Ksu Register Should Be      ${CRYPTO0IF_REG}  ${CRYPTOINT_MASK}
    Ksu Register Should Be      ${CRYPTO1IF_REG}  ${CRYPTOINT_MASK}
    Ksu Register Should Be      ${IRKIEN_REG}  ${IRKINT_MASK}
    Ksu Register Should Be      ${ROOTBASEADDRMETADATA_REG}  ${METADATA_MASK}
    Ksu Register Should Be      ${EN_REG}  0x1

Ksu Setup Done Follows The Provisioned Keys
    [Documentation]    The SE sets SETUPDONE once it has put a key in the KSU. Host crypto waits for it.
    Create Machine
    Ksu Register Should Be      ${INFO_REG}  0x0

    Add Key                     1
    Ksu Register Should Be      ${INFO_REG}  0x1

    Add Key                     2
    Remove Key                  1
    Ksu Register Should Be      ${INFO_REG}  0x1

    Remove Key                  2
    Ksu Register Should Be      ${INFO_REG}  0x0

Ksu Reset Removes The Keys
    Create Machine
    Add Key                     1
    Ksu Register Should Be      ${INFO_REG}  0x1

    Execute Command             machine Reset

    Ksu Register Should Be      ${INFO_REG}  0x0
    Ksu Register Should Be      ${ROOTCTRL_REG}  0x6

Ksu Interrupt Flags Are Not Write One To Clear
    [Documentation]    The flag registers are plain read/write bits: a write stores the value, and software
    ...                clears flags through the CLR alias. Writing 1 to a flag must not clear it.
    Create Machine
    Write Ksu Register          ${IRKIF_REG}  0x5

    Write Ksu Register          ${IRKIF_REG}  0x5
    Ksu Register Should Be      ${IRKIF_REG}  0x5

    ${clr}=                     Evaluate  ${IRKIF_REG} + ${CLR_ALIAS}
    Write Ksu Register          ${clr}  0x1
    Ksu Register Should Be      ${IRKIF_REG}  0x4

    ${set}=                     Evaluate  ${IRKIF_REG} + ${SET_ALIAS}
    Write Ksu Register          ${set}  0x2
    Ksu Register Should Be      ${IRKIF_REG}  0x6

    ${tgl}=                     Evaluate  ${IRKIF_REG} + ${TGL_ALIAS}
    Write Ksu Register          ${tgl}  0x7
    Ksu Register Should Be      ${IRKIF_REG}  0x1

Ksu Irq Needs A Flag And Its Enable
    [Documentation]    Software sets the flag itself, as nothing in the model raises one.
    Create Machine
    Irq Should Be Unset

    Write Ksu Register          ${IRKIF_REG}  0x4
    Irq Should Be Unset

    Write Ksu Register          ${IRKIEN_REG}  0x2
    Irq Should Be Unset

    Write Ksu Register          ${IRKIEN_REG}  0x4
    Irq Should Be Set

    Write Ksu Register          ${IRKIEN_REG}  0x0
    Irq Should Be Unset

Ksu Irq Is Raised By Each Interface
    [Documentation]    The IRK, CRYPTO0 and CRYPTO1 interfaces each have their own flags and enables, and
    ...                they all drive the same IRQ line.
    Create Machine

    Write Ksu Register          ${CRYPTO0IEN_REG}  0x8
    Write Ksu Register          ${CRYPTO0IF_REG}  0x8
    Irq Should Be Set
    Write Ksu Register          ${CRYPTO0IF_REG}  0x0
    Irq Should Be Unset

    Write Ksu Register          ${CRYPTO1IEN_REG}  0x1
    Write Ksu Register          ${CRYPTO1IF_REG}  0x1
    Irq Should Be Set
    ${clr}=                     Evaluate  ${CRYPTO1IF_REG} + ${CLR_ALIAS}
    Write Ksu Register          ${clr}  0x1
    Irq Should Be Unset

Ksu Acknowledges The Key Request Lock
    [Documentation]    No key request is ever in flight, so KEYREQLOCKACK follows KEYREQLOCK immediately.
    Create Machine
    Ksu Register Should Be      ${STATUS_REG}  0x0

    Write Ksu Register          ${ROOTCTRL_REG}  0x7
    Ksu Register Should Be      ${STATUS_REG}  0x1

    Write Ksu Register          ${ROOTCTRL_REG}  0x6
    Ksu Register Should Be      ${STATUS_REG}  0x0
