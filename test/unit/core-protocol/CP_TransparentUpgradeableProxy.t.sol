// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// Internal Dependencies
import {
    CP_TransparentUpgradeableProxy
} from "@cp/CP_TransparentUpgradeableProxy.sol";
import {CP_Beacon, CP_IBeacon} from "@cp/CP_Beacon.sol";
import {CP_BeaconProxy} from "@cp/CP_BeaconProxy.sol";

// Internal Interfaces
import {
    CP_ITransparentUpgradeableProxy
} from "@cp/interfaces/CP_ITransparentUpgradeableProxy.sol";

// Mocks
import {
    CP_TransparentUpgradeableProxy,
    CP_TransparentUpgradeableProxy_Exposed
} from "@mocks/core-protocol/CP_TransparentUpgradeableProxy_Exposed.sol";
import {CP_BeaconMock} from "@mocks/core-protocol/CP_BeaconMock.sol";
import {
    CP_ModuleImplementationV1Mock
} from "@mocks/core-protocol/CP_ModuleImplementationV1Mock.sol";
import {
    CP_ModuleImplementationV2Mock
} from "@mocks/core-protocol/CP_ModuleImplementationV2Mock.sol";

contract CP_TransparentUpgradeableProxyTest is Test {
    // SuT
    CP_TransparentUpgradeableProxy proxy;
    CP_TransparentUpgradeableProxy_Exposed proxyMock;

    // Mocks
    CP_BeaconMock beacon;
    CP_ModuleImplementationV1Mock implementation1;
    CP_ModuleImplementationV2Mock implementation2;

    uint initialMajorVersion = 1;
    uint initialMinorVersion = 0;
    uint initialPatchVersion = 0;

    address admin = makeAddr("admin");

    // ERC1967Utils
    event AdminChanged(address previousAdmin, address newAdmin);

    function setUp() public {
        beacon = new CP_BeaconMock();

        implementation1 = new CP_ModuleImplementationV1Mock();
        implementation2 = new CP_ModuleImplementationV2Mock();

        beacon.overrideImplementation(address(implementation1));
        beacon.overrideVersion(
            initialMajorVersion, initialMinorVersion, initialPatchVersion
        );

        proxy = new CP_TransparentUpgradeableProxy(beacon, admin, bytes(""));

        proxyMock = new CP_TransparentUpgradeableProxy_Exposed(
            beacon, admin, bytes("")
        );
    }

    function testDeploymentInvariants() public {
        beacon = new CP_BeaconMock();

        implementation1 = new CP_ModuleImplementationV1Mock();
        beacon.overrideImplementation(address(implementation1));
        beacon.overrideVersion(
            initialMajorVersion, initialMinorVersion, initialPatchVersion
        );

        vm.expectEmit(true, true, true, true);
        emit AdminChanged(address(0), admin);

        proxyMock = new CP_TransparentUpgradeableProxy_Exposed(
            beacon, admin, bytes("")
        );

        assertEq(proxyMock.direct__admin(), admin);
        assertEq(proxyMock.direct__beacon(), address(beacon));
        assertEq(proxyMock.direct__implementation(), address(implementation1));
        (
            uint returnedMajorVersion,
            uint returnedMinorVersion,
            uint returnedPatchVersion
        ) = proxyMock.version();
        assertEq(returnedMajorVersion, initialMajorVersion);
        assertEq(returnedMinorVersion, initialMinorVersion);
        assertEq(returnedPatchVersion, initialPatchVersion);
    }

    function test_fallbackUsesProxyForEveryoneButAdmin(address user) public {
        vm.assume(user != admin);

        vm.prank(user);
        CP_ModuleImplementationV1Mock(address(proxy)).getMockVersion();
    }

    function test_fallbackFailsIfAdminCallsWithWrongMsgSig(bytes4 sig) public {
        vm.assume(
            sig
                != CP_ITransparentUpgradeableProxy.upgradeToNewestVersion
                .selector
        );

        vm.expectRevert(
            CP_TransparentUpgradeableProxy.MosaicTransparentUpgradeableProxy__ProxyDeniedAdminAccess
                .selector
        );

        vm.prank(admin);
        (bool success,) = address(proxy).call(abi.encode(sig));
        assertEq(success, true);
    }

    function test_fallbackWorksIfAdminCallsUpgradeToNewestVersion() public {
        proxyMock.flipUpgradeToNewestVersionActive();

        vm.prank(admin);
        (bool success,) = address(proxyMock)
            .call(
                abi.encode(
                    CP_ITransparentUpgradeableProxy.upgradeToNewestVersion
                    .selector
                )
            );
        assertEq(success, true);
        assertEq(proxyMock.upgradeToNewestVersionCalledCounter(), 1);
    }

    function testDirectUpgradeToNewestVersion() public {
        beacon.overrideImplementation(address(implementation2));
        beacon.overrideVersion(
            initialMajorVersion + 1,
            initialMinorVersion + 1,
            initialPatchVersion + 1
        );

        proxyMock.direct_upgradeToNewestVersion();
        assertEq(
            CP_ModuleImplementationV2Mock(address(proxyMock)).getMockVersion(),
            2
        );

        (
            uint returnedMajorVersion,
            uint returnedMinorVersion,
            uint returnedPatchVersion
        ) = proxyMock.version();
        assertEq(returnedMajorVersion, initialMajorVersion + 1);
        assertEq(returnedMinorVersion, initialMinorVersion + 1);
        assertEq(returnedPatchVersion, initialPatchVersion + 1);
    }
}
