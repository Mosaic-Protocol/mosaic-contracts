// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

// Internal Dependencies
import {
    CP_WorkflowCoordinatorMock
} from "@mocks/core-protocol/CP_WorkflowCoordinatorMock.sol";
import {CP_FeeRegistry} from "@cp/CP_FeeRegistry.sol";
import {
    CP_ProtocolAdminMock
} from "@mocks/core-protocol/CP_ProtocolAdminMock.sol";
import {CP_TransactionRelay} from "@cp/CP_TransactionRelay.sol";
import {
    CP_ModuleFactoryMock
} from "@mocks/core-protocol/CP_ModuleFactoryMock.sol";

// Internal Interfaces
import {
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IModule.sol";

// Mocks
import {
    CP_WorkflowCoordinatorMock
} from "@mocks/core-protocol/CP_WorkflowCoordinatorMock.sol";
import {
    VM_VaultManagerMock
} from "@mocks/vault-management/VM_VaultManagerMock.sol";
import {
    AG_AuthorizerMock
} from "@mocks/access-and-governance/AG_AuthorizerMock.sol";
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";
import {
    PR_PaymentProcessorMock,
    PR_IPaymentProcessor
} from "@mocks/payments-and-rewards/PR_PaymentProcessorMock.sol";
// External Dependencies
import {
    TransparentUpgradeableProxy
} from "@oz/proxy/transparent/TransparentUpgradeableProxy.sol";
/**
 * @dev Base class for module implementation test contracts.
 */

abstract contract ModuleTest is Test {
    CP_WorkflowCoordinatorMock _orchestrator;

    // Mocks
    VM_VaultManagerMock _fundingManager;
    AG_AuthorizerMock _authorizer;
    ERC20Mock _token = new ERC20Mock("Mock Token", "MOCK", 18);
    PR_PaymentProcessorMock _paymentProcessor = new PR_PaymentProcessorMock();

    CP_ProtocolAdminMock governor = new CP_ProtocolAdminMock();
    CP_ModuleFactoryMock moduleFactory = new CP_ModuleFactoryMock();

    CP_FeeRegistry feeManager;
    address treasury = makeAddr("treasury");

    // Deploy a forwarder used to enable metatransactions
    CP_TransactionRelay _forwarder = new CP_TransactionRelay();

    // CP_WorkflowCoordinator Constants
    uint constant _ORCHESTRATOR_ID = 1;

    // CP_Module Constants
    uint constant _MAJOR_VERSION = 1;
    uint constant _MINOR_VERSION = 0;
    uint constant _PATCH_VERSION = 0;
    string constant _URL = "https://github.com/organization/module";
    string constant _TITLE = "CP_Module";

    CP_IModule.Metadata _METADATA = CP_IModule.Metadata(
        _MAJOR_VERSION, _MINOR_VERSION, _PATCH_VERSION, _URL, _TITLE
    );

    //--------------------------------------------------------------------------
    // Setup
    function _setUpOrchestrator(CP_IModule module) internal virtual {
        // Needs to be a proxy for the notInitialized Check
        feeManager = CP_FeeRegistry(
            address(
                new TransparentUpgradeableProxy( // based on openzeppelins TransparentUpgradeableProxy
                    address(new CP_FeeRegistry()), // Implementation Address
                    address(this), // Admin
                    bytes("") // data field that could have been used for calls, but not necessary
                )
            )
        );
        feeManager.init(address(this), treasury, 0, 0);
        governor.setFeeManager(address(feeManager));

        address[] memory modules = new address[](1);
        modules[0] = address(module);

        address impl =
            address(new CP_WorkflowCoordinatorMock(address(_forwarder)));
        _orchestrator = CP_WorkflowCoordinatorMock(Clones.clone(impl));

        impl = address(new VM_VaultManagerMock());
        _fundingManager = VM_VaultManagerMock(Clones.clone(impl));

        impl = address(new AG_AuthorizerMock());
        _authorizer = AG_AuthorizerMock(Clones.clone(impl));

        _orchestrator.init(
            _ORCHESTRATOR_ID,
            address(moduleFactory),
            modules,
            _fundingManager,
            _authorizer,
            _paymentProcessor,
            governor
        );

        _authorizer.init(_orchestrator, _METADATA, abi.encode(address(this)));

        _fundingManager.init(_orchestrator, _METADATA, abi.encode(""));
        _fundingManager.setToken(IERC20(address(_token)));
    }

    //--------------------------------------------------------------------------
    // Test: Initialization
    //
    // MUST be implemented in downstream contract.

    function testInit() public virtual;

    function testReinitFails() public virtual;

    //--------------------------------------------------------------------------
    // Assertion Helper Functions
    //
    // Prefixed with `_assert`.

    //--------------------------------------------------------------------------
    // Fuzzer Helper Functions
    //
    // Prefixed with `_assume`.

    //--------------------------------------------------------------------------
    // Helpers

    /// This function is intended to help in the case the number is intended to be converted into a token with a different decimal value.
    /// @param  number The number to be bounded
    /// @param  tokenDecimals The number of decimals the token which will be converted has
    /// @param  min The minimum value the number can be
    /// @param  max The maximum value the number can be, including the referenceDecimals
    /// @param  referenceDecimals The number of decimals the reference token has, which the token will be converted into
    /// @return amount The bounded number
    function _bound_for_decimal_conversion(
        uint number,
        uint min,
        uint max,
        uint tokenDecimals,
        uint referenceDecimals
    ) internal view returns (uint amount) {
        assert(tokenDecimals <= referenceDecimals);

        uint decimalDiff = referenceDecimals - tokenDecimals;
        uint newMax = max / 10 ** decimalDiff;

        amount = bound(number, min, newMax);
    }

    function _assumeNonEmptyString(string memory a) internal pure {
        vm.assume(bytes(a).length != 0);
    }

    function _assumeTimestampNotInPast(uint a) internal view {
        vm.assume(a >= block.timestamp);
    }

    // assumeElemNotInSet functions for different types:

    function _assumeElemNotInSet(address[] memory set, address elem)
        internal
        pure
    {
        for (uint i; i < set.length; ++i) {
            vm.assume(elem != set[i]);
        }
    }

    function _assumeElemNotInSet(uint[] memory set, uint elem) internal pure {
        for (uint i; i < set.length; ++i) {
            vm.assume(elem != set[i]);
        }
    }

    function _assumeElemNotInSet(string[] memory set, string memory elem)
        internal
        pure
    {
        for (uint i; i < set.length; ++i) {
            vm.assume(keccak256(bytes(elem)) != keccak256(bytes(set[i])));
        }
    }

    function _assumeElemNotInSet(bytes[] memory set, bytes memory elem)
        internal
        pure
    {
        for (uint i; i < set.length; ++i) {
            vm.assume(
                keccak256(abi.encodePacked(elem))
                    != keccak256(abi.encodePacked(set[i]))
            );
        }
    }

    // Address Sanity Checkers
    mapping(address => bool) addressCache;

    function _assumeValidAddresses(address[] memory addresses) internal {
        for (uint i; i < addresses.length; ++i) {
            _assumeValidAddress(addresses[i]);

            // Assume address unique.
            vm.assume(!addressCache[addresses[i]]);

            // Add address to cache.
            addressCache[addresses[i]] = true;
        }
    }

    function _assumeValidAddress(address user) internal view {
        address[] memory invalids = _createInvalidAddresses();

        for (uint i; i < invalids.length; ++i) {
            vm.assume(user != invalids[i]);
        }
    }

    function _createInvalidAddresses()
        internal
        view
        returns (address[] memory)
    {
        address[] memory modules = _orchestrator.listModules();

        address[] memory invalids = new address[](modules.length + 4);

        for (uint i; i < modules.length; ++i) {
            invalids[i] = modules[i];
        }

        invalids[invalids.length - 4] = address(0);
        invalids[invalids.length - 3] = address(this);
        invalids[invalids.length - 2] = address(_orchestrator);
        invalids[invalids.length - 1] = address(_token);

        return invalids;
    }

    function _addLogicModuleToOrchestrator(address _logicModule) internal {
        _orchestrator.initiateAddModuleWithTimelock(_logicModule);
        vm.warp(block.timestamp + 73 hours);
        _orchestrator.executeAddModule(_logicModule);
    }

    function _addPaymentProcessorToOrchestrator(address paymentProcessor_)
        internal
    {
        _orchestrator.initiateSetPaymentProcessorWithTimelock(
            PR_IPaymentProcessor(paymentProcessor_)
        );
        vm.warp(block.timestamp + 73 hours);
        _orchestrator.executeSetPaymentProcessor(
            PR_IPaymentProcessor(paymentProcessor_)
        );
    }
}
