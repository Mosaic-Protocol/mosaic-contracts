// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// Internal Dependencies
import {CP_Beacon, CP_IBeacon} from "@cp/CP_Beacon.sol";
import {CP_BeaconProxy} from "@cp/CP_BeaconProxy.sol";

// Mocks
import {CP_BeaconMock} from "@mocks/core-protocol/CP_BeaconMock.sol";
import {
    CP_ModuleImplementationV1Mock
} from "@mocks/core-protocol/CP_ModuleImplementationV1Mock.sol";

contract CP_BeaconProxyTest is Test {
    // SuT
    CP_BeaconProxy proxy;

    // Mocks
    CP_BeaconMock beacon;
    CP_ModuleImplementationV1Mock implementation;

    // Events copied from SuT
    event BeaconUpgraded(CP_IBeacon indexed beacon);

    function setUp() public {
        beacon = new CP_BeaconMock();

        implementation = new CP_ModuleImplementationV1Mock();
        beacon.overrideImplementation(address(implementation));

        proxy = new CP_BeaconProxy(beacon);
    }

    function testDeploymentInvariants() public {
        vm.expectEmit(true, true, true, true);
        emit BeaconUpgraded(beacon);

        CP_BeaconProxy localProxy = new CP_BeaconProxy(beacon);

        (uint majorVersion, uint minorVersion, uint patchVersion) =
            localProxy.version();
        assertEq(majorVersion, 0);
        assertEq(minorVersion, 0);
        assertEq(patchVersion, 0);
    }
}
