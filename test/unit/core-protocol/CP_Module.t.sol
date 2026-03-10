// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";

import {IERC20} from "@oz/token/ERC20/IERC20.sol";

import {IERC165} from "@oz/utils/introspection/IERC165.sol";

// Internal Dependencies
import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";

// Internal Libraries
import {L_Metadata} from "@lib/L_Metadata.sol";

// Internal Interfaces
import {
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IModule.sol";

import {CP_WorkflowCoordinator} from "@cp/CP_WorkflowCoordinator.sol";

// Mocks
import {CP_ModuleMock} from "@mocks/core-protocol/CP_ModuleMock.sol";
import {
    VM_VaultManagerMock
} from "@mocks/vault-management/VM_VaultManagerMock.sol";
import {
    AG_AuthorizerMock
} from "@mocks/access-and-governance/AG_AuthorizerMock.sol";
import {
    PR_PaymentProcessorMock
} from "@mocks/payments-and-rewards/PR_PaymentProcessorMock.sol";
import {B_PaymentClientMock} from "@mocks/base/B_PaymentClientMock.sol";
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

contract CP_ModuleTest is ModuleTest {
    // SuT
    CP_ModuleMock module;

    bytes _CONFIGDATA = bytes("");

    //--------------------------------------------------------------------------
    // Events

    /// @notice Module has been initialized.
    /// @param  parentOrchestrator The address of the orchestrator the module is linked to.
    /// @param  metadata The metadata of the module.
    event ModuleInitialized(
        address indexed parentOrchestrator, CP_IModule.Metadata metadata
    );

    function setUp() public {
        address impl = address(new CP_ModuleMock());
        module = CP_ModuleMock(Clones.clone(impl));

        _setUpOrchestrator(module);

        vm.expectEmit(true, true, true, false);
        emit ModuleInitialized(address(_orchestrator), _METADATA);

        module.init(_orchestrator, _METADATA, _CONFIGDATA);
    }

    //--------------------------------------------------------------------------
    // Tests: Initialization

    function testSupportsInterface() public {
        assertTrue(module.supportsInterface(type(CP_IModule).interfaceId));
    }

    function testInit() public override {
        // CP_WorkflowCoordinator correctly written to storage.
        assertEq(address(module.orchestrator()), address(_orchestrator));

        // Identifier correctly computed.
        assertEq(module.identifier(), L_Metadata.identifier(_METADATA));

        // Version correctly set.
        uint majorVersion;
        uint minorVersion;
        uint patchVersion;
        (majorVersion, minorVersion, patchVersion) = module.version();
        assertEq(majorVersion, _MAJOR_VERSION);
        assertEq(minorVersion, _MINOR_VERSION);
        assertEq(patchVersion, _PATCH_VERSION);

        // _URL correctly set.
        assertEq(module.url(), _URL);

        // _TITLE correctly set.
        assertEq(module.title(), _TITLE);
    }

    function testInitFailsForNonInitializerFunction() public {
        address impl = address(new CP_ModuleMock());
        module = CP_ModuleMock(Clones.clone(impl));

        vm.expectRevert(OZErrors.Initializable__NotInitializing);
        module.initNoInitializer(_orchestrator, _METADATA, _CONFIGDATA);
    }

    function testReinitFails() public override {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        module.init(_orchestrator, _METADATA, _CONFIGDATA);
    }

    function testInitFailsForInvalidOrchestrator() public {
        address impl = address(new CP_ModuleMock());
        module = CP_ModuleMock(Clones.clone(impl));

        vm.expectRevert(CP_IModule.Module__InvalidOrchestratorAddress.selector);
        module.init(CP_IWorkflowCoordinator(address(0)), _METADATA, _CONFIGDATA);
    }

    function testInitFailsIfMetadataInvalid() public {
        address impl = address(new CP_ModuleMock());
        module = CP_ModuleMock(Clones.clone(impl));

        // Invalid if _URL empty.
        vm.expectRevert(CP_IModule.Module__InvalidMetadata.selector);
        module.init(
            _orchestrator,
            CP_IModule.Metadata(
                _MAJOR_VERSION, _MINOR_VERSION, _PATCH_VERSION, "", _TITLE
            ),
            _CONFIGDATA
        );

        // Invalid if _TITLE empty.
        vm.expectRevert(CP_IModule.Module__InvalidMetadata.selector);
        module.init(
            _orchestrator,
            CP_IModule.Metadata(
                _MAJOR_VERSION, _MINOR_VERSION, _PATCH_VERSION, _URL, ""
            ),
            _CONFIGDATA
        );
    }

    //--------------------------------------------------------------------------
    // Role Functions

    function testGrantModuleRole(bytes32 role, address addr) public {
        vm.assume(addr != address(0));

        vm.startPrank(address(this));

        module.grantModuleRole(role, addr);

        bytes32 roleId = _authorizer.generateRoleId(address(module), role);
        bool isAuthorized = _authorizer.checkRoleMembership(roleId, addr);
        assertTrue(isAuthorized);

        vm.stopPrank();
    }

    function testGrantModuleRoleBatched(bytes32 role, address[] memory addrs)
        public
    {
        vm.startPrank(address(this));

        for (uint i = 0; i < addrs.length; i++) {
            vm.assume(addrs[i] != address(0));
        }

        module.grantModuleRoleBatched(role, addrs);

        for (uint i = 0; i < addrs.length; i++) {
            bytes32 roleId = _authorizer.generateRoleId(address(module), role);
            bool isAuthorized =
                _authorizer.checkRoleMembership(roleId, addrs[i]);
            assertTrue(isAuthorized);
        }

        vm.stopPrank();
    }

    function testRevokeModuleRole(bytes32 role, address addr) public {
        vm.assume(addr != address(0));

        vm.startPrank(address(this));

        module.grantModuleRole(role, addr);

        bytes32 roleId = _authorizer.generateRoleId(address(module), role);
        bool isAuthorizedBefore = _authorizer.checkRoleMembership(roleId, addr);
        assertTrue(isAuthorizedBefore);

        module.revokeModuleRole(role, addr);

        bool isAuthorizedAfter = _authorizer.checkRoleMembership(roleId, addr);
        assertFalse(isAuthorizedAfter);

        vm.stopPrank();
    }

    function testRevokeModuleRoleBatched(bytes32 role, address[] memory addrs)
        public
    {
        vm.startPrank(address(this));

        for (uint i = 0; i < addrs.length; i++) {
            vm.assume(addrs[i] != address(0));
        }

        module.grantModuleRoleBatched(role, addrs);

        bytes32 roleId = _authorizer.generateRoleId(address(module), role);

        for (uint i = 0; i < addrs.length; i++) {
            bool isAuthorizedBefore =
                _authorizer.checkRoleMembership(roleId, addrs[i]);
            assertTrue(isAuthorizedBefore);
        }

        module.revokeModuleRoleBatched(role, addrs);

        for (uint i = 0; i < addrs.length; i++) {
            bool isAuthorizedAfter =
                _authorizer.checkRoleMembership(roleId, addrs[i]);
            assertFalse(isAuthorizedAfter);
        }

        vm.stopPrank();
    }

    //--------------------------------------------------------------------------
    // FeeManager

    function testGetFeeManagerCollateralFeeData(bytes4 functionSelector)
        public
    {
        uint setFee = 100;
        address treasury = makeAddr("customTreasury");

        // Set treasury
        feeManager.setWorkflowTreasury(address(_orchestrator), treasury);

        // set fee
        feeManager.setCollateralWorkflowFee(
            address(_orchestrator),
            address(module),
            functionSelector,
            true,
            setFee
        );

        (uint returnFee, address returnTreasury) =
            module.original_getFeeManagerCollateralFeeData(functionSelector);

        assertEq(returnFee, setFee);
        assertEq(returnTreasury, treasury);
    }

    function testGetFeeManagerIssuanceFeeData(bytes4 functionSelector) public {
        uint setFee = 100;
        address treasury = makeAddr("customTreasury");

        // Set treasury
        feeManager.setWorkflowTreasury(address(_orchestrator), treasury);

        // set fee
        feeManager.setIssuanceWorkflowFee(
            address(_orchestrator),
            address(module),
            functionSelector,
            true,
            setFee
        );

        (uint returnFee, address returnTreasury) =
            module.original_getFeeManagerIssuanceFeeData(functionSelector);

        assertEq(returnFee, setFee);
        assertEq(returnTreasury, treasury);
    }

    //--------------------------------------------------------------------------
    // ERC2771

    function test_msgSender(address signer, address sender, bool fromForwarder)
        public
    {
        vm.assume(sender != address(_forwarder));

        // Activate the trustedForwarder connection
        _orchestrator.flipConnectToTrustedForwarder();

        // setup function signature that will trigger the _msgSender
        bytes memory originalCallData =
            abi.encodeWithSignature("original_msgSender()");

        // this should add the 20 bytes of the address to the end of the calldata
        bytes memory metaTxCallData = abi.encodePacked(originalCallData, signer);

        if (fromForwarder) {
            sender = address(_forwarder);
        }
        // use call to properly use the added address at the end of the callData
        vm.prank(sender);
        (bool success, bytes memory returndata) =
            address(module).call(metaTxCallData);

        assertTrue(success);

        // Decode the correct perceivedAddress out of the call returndata
        address perceivedSender = abi.decode(returndata, (address));

        if (fromForwarder) {
            // If from Forwarder it should recognize the signer as the sender
            assertEq(perceivedSender, signer);
        } else {
            // If not it should be the sender
            assertEq(perceivedSender, sender);
        }
    }

    function test_msgData(address signer, address sender, bool fromForwarder)
        public
    {
        vm.assume(sender != address(_forwarder));

        // Activate the trustedForwarder connection
        _orchestrator.flipConnectToTrustedForwarder();

        // setup function signature that will trigger the _msgData
        bytes memory originalCallData =
            abi.encodeWithSignature("original_msgData()");

        // this should add the 20 bytes of the address to the end of the calldata
        bytes memory metaTxCallData = abi.encodePacked(originalCallData, signer);

        if (fromForwarder) {
            sender = address(_forwarder);
        }
        // use call to properly use the added address at the end of the callData
        vm.prank(sender);
        (bool success, bytes memory returndata) =
            address(module).call(metaTxCallData);

        assertTrue(success);

        // Decode the correct perceivedData out of the call returndata
        bytes memory perceivedData = abi.decode(returndata, (bytes));

        if (fromForwarder) {
            // If from Forwarder it should have clipped the data to the size before the signer was added
            assertEq(perceivedData, originalCallData);
        } else {
            // If not it should be full data without the clipping
            assertEq(perceivedData, metaTxCallData);
        }
    }

    //--------------------------------------------------------------------------
    // Modifier

    /* Test modifier onlyPaymentClient
        ├── given the caller is not a PaymentClient
        │   └── when the function modifierOnlyPaymentClientCheck() gets called
        │       └── then it should revert
        └── given the caller is a PaymentClient module
            └── and the PaymentClient module is not registered in the Orchestrator
                └── when the function modifierOnlyPaymentClientCheck() gets called
                    └── then it should revert
    */

    function testOnlyPaymentClientModifier_worksGivenCallerIsNotPaymentClient(address _notPaymentClient)
        public
    {
        vm.prank(address(_notPaymentClient));
        vm.expectRevert(CP_IModule.Module__OnlyCallableByPaymentClient.selector);
        module.modifierOnlyPaymentClientCheck();
    }

    function testOnlyPaymentClientModifier_worksGivenCallerIsPaymentClientButNotRegisteredModule()
        public
    {
        B_PaymentClientMock _erc20PaymentClientMock = new B_PaymentClientMock();

        vm.prank(address(_erc20PaymentClientMock));
        vm.expectRevert(CP_IModule.Module__OnlyCallableByPaymentClient.selector);
        module.modifierOnlyPaymentClientCheck();
    }

    function testValidAddress(address adr) public {
        if (adr == address(0) || adr == address(module)) {
            vm.expectRevert(CP_IModule.Module__InvalidAddress.selector);
        }
        module.modifierOnlyValidAddressCheck(adr);
    }
}
