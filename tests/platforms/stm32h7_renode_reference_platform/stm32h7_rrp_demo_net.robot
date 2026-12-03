*** Settings ***
Resource                            stm32h7_rrp.resource

*** Variables ***
@{COMMANDS}
...                                 arp.*
...                                 conn.*
...                                 dhcpv4.*
...                                 dns.*
...                                 iface.*
...                                 ipv4.*
...                                 ipv6.*
...                                 mem.*
...                                 ping.*
...                                 pkt.*
...                                 pmtu.*
...                                 route.*
...                                 sockets.*
...                                 stats.*
...                                 udp.*

@{NET_MEM_COMMAND}
...                                 0x24001.*14.*RX
...                                 0x24001.*14.*TX
...                                 0x24001.*36.*RX DATA
...                                 0x24001.*36.*TX DATA

${NODE1_IP}                         10.123.123.7
${NODE2_IP}                         10.123.123.9

${NODE1_IPV6}                       2001:db8::1
${NODE2_IPV6}                       2001:db8::2

${IPv4_ADDR}                        10.123.123.5
${IPV6_ADDR}                        2001:db8::1

*** Keywords ***
Verify Sent Packets Count
    [Arguments]                     ${testerId}  ${count}
    ${testerId} Should Respond With
    ...                             net stats iface 1
    ...                             IPv4\\s+recv\\s+\\d\\s+sent\\s+${count}\\s+drop  treatAsRegex=true

Verify ARP Cache Empty
    [Arguments]                     ${testerId}
    ${testerId} Should Respond With
    ...                             net arp
    ...                             ARP cache is empty.

Verify Route
    [Arguments]                     ${testerId}  ${ip_addr}
    ${testerId} Should Respond With
    ...                             net route check ${ip_addr}
    ...                             IPv4 route to ${ip_addr} is via interface 1

Should ${opt:(Have|Not Have)} ${ipVersion:(IPv4|IPv6)} Address
    [Arguments]                     ${ipAddress}
    IF  $ipVersion == "IPv4"
        Write Line To Uart              net ipv4
    ELSE
        Write Line To Uart              net ipv6
    END
    Wait For Line On Uart           ${ipVersion} addresses for interface 1 \\(0x.*\\) \\(Ethernet\\)  treatAsRegex=true
    IF  $opt == "Not Have"
        Should Not Be On Uart           manual.*${ipAddress}.*  treatAsRegex=true
    ELSE
        Wait For Line On Uart           manual.*${ipAddress}.*  treatAsRegex=true
    END

*** Test Cases ***
Should List NET Commands
    Prepare Machine
    Should Respond With             net
    ...                             ${COMMANDS}  treatAsRegex=true
    Provides                        MachineBooted

Should Execute NET IFACE
    Requires                        MachineBooted

    Write Line To Uart              net iface down 1
    Should Not Respond With         net iface
    ...                             Link addr : 02:80:E1:.*  treatAsRegex=true

    Write Line To Uart              net iface up 1
    Should Respond With             net iface
    ...                             Link addr : 02:80:E1:.*  treatAsRegex=true

    Should Respond With             net iface set_link 1 10
    ...                             phy_mii: PHY (0) Link speed 10 Mb, half duplex

Should Execute NET IPv4
    Requires                        MachineBooted

    Should Not Have IPv4 Address    ${IPV4_ADDR}

    # add
    Write Line To Uart              net ipv4 add 1 ${IPV4_ADDR} 255.255.255.0
    Should Have IPv4 Address        ${IPV4_ADDR}

    # del
    Write Line To Uart              net ipv4 del 1 ${IPV4_ADDR}
    Should Not Have IPv4 Address    ${IPV4_ADDR}

    # gateway
    Should Not Respond With         net iface
    ...                             IPv4 gateway : 10.123.123.255

    Write Line To Uart              net ipv4 gateway 1 10.123.123.255
    Should Respond With             net iface
    ...                             IPv4 gateway : 10.123.123.255

Should Execute NET IPv6
    Requires                        MachineBooted

    Should Not Have IPv6 Address    ${IPV6_ADDR}

    # add
    Write Line To Uart              net ipv6 add 1 ${IPV6_ADDR}
    Should Have IPv6 Address        ${IPV6_ADDR}

    # del
    Write Line To Uart              net ipv6 del 1 ${IPV6_ADDR}
    Should Not Have IPv6 Address    ${IPV6_ADDR}

Should Execute NET MEM
    Requires                        MachineBooted
    Should Respond With             net mem
    ...                             ${NET_MEM_COMMAND}  treatAsRegex=true

Should Ping And Verify Network With DHCP
    ${tester1}  ${tester2}=         Prepare Two Machines

    # 1) configure server
    Write Line To Uart              net ipv4 add 1 10.123.123.5 255.255.255.0  testerId=${tester1}
    Write Line To Uart              net ipv4 gateway 1 10.123.123.255  testerId=${tester1}
    Write Line To Uart              net dhcpv4 server start 1 10.123.123.128  testerId=${tester1}

    # 2) configure client
    Write Line To Uart              net dhcpv4 client start 1  testerId=${tester2}

    # 3) ping
    ${tester2} Should Respond With  net ping 10.123.123.5
    ...                             28 bytes from 10.123.123.5 to 10.123.123.128: icmp_seq=\\d ttl=64 time=0 ms  treatAsRegex=true

Should Execute NET UDP
    ${tester1}  ${tester2}=         Prepare Two Machines

    # 1) set IP address
    Write Line To Uart              net ipv6 add 1 2001:db8::1  testerId=${tester1}
    Write Line To Uart              net ipv6 add 1 2001:db8::2  testerId=${tester2}

    # `net udp send` needs some time after after setting the ip address
    Execute Command                 emulation RunFor "1"

    # 2) send message to valid destination
    ${tester1} Should Respond With  net udp send 2001:db8::2 4242 "hello from Zephyr"
    ...                             Message sent

    # 3) send message to invalid destination
    ${tester1} Should Respond With  net udp send 2001:db8::3 4242 "hello from Zephyr again"
    ...                             UDP packet sending failed

Should Ping And Verify IPv4 Network
    ${tester1}  ${tester2}=         Prepare Two Machines

    # 1) check ipv4 packets sent/received
    Verify Sent Packets Count       ${tester1}  0
    Verify Sent Packets Count       ${tester2}  0

    # 2) check arp cache
    Verify ARP Cache Empty          ${tester1}
    Verify ARP Cache Empty          ${tester2}

    # 3) set IP address
    Write Line To Uart              net ipv4 add 1 ${NODE1_IP} 255.255.255.0  testerId=${tester1}
    Write Line To Uart              net ipv4 add 1 ${NODE2_IP} 255.255.255.0  testerId=${tester2}

    # 4) net route check
    Verify Route                    ${tester1}  ${NODE2_IP}
    Verify Route                    ${tester2}  ${NODE1_IP}

    # 5) ping
    ${tester2} Should Respond With  net ping ${NODE1_IP}
    ...                             3 packets transmitted

    Verify Sent Packets Count       ${tester1}  3

    # 6) check arp cache
    ${tester1} Should Respond With  net arp
    ...                             \\[ 0\\] 1.*02:80:E1:.* ${NODE2_IP}  treatAsRegex=true

    ${tester1} Should Respond With  net pmtu
    ...                             \\[ 1\\].*${NODE2_IP}.*1500.*\\d+  treatAsRegex=true

Should Ping And Verify IPv6 Network
    ${tester1}  ${tester2}=         Prepare Two Machines

    ${tester1} Should Respond With  net nbr
    ...                             No neighbors.

    # 1) set IP address
    Write Line To Uart              net ipv6 add 1 ${NODE1_IPV6}  testerId=${tester1}
    Write Line To Uart              net ipv6 add 1 ${NODE2_IPV6}  testerId=${tester2}

    # 2) ping
    ${tester2} Should Respond With  net ping ${NODE1_IPV6}
    ...                             8 bytes from ${NODE1_IPV6} to ${NODE2_IPV6}: icmp_seq=\\d ttl=64 time=0 ms  treatAsRegex=true
    Wait For Line On Uart           3 packets transmitted  testerId=${tester2}

    ${tester1} Should Respond With  net nbr
    ...                             \\s+${NODE2_IPV6}  treatAsRegex=true

    ${tester2} Should Respond With  net nbr rm ${NODE1_IPV6}
    ...                             Neighbor ${NODE1_IPV6} removed.

    ${tester2} Should Respond With  net nbr
    ...                             No neighbors.
