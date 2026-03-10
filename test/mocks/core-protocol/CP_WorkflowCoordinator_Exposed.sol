// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Internal Interfaces
import {B_IModuleManager} from "@base/interfaces/B_IModuleManager.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {AG_IAuthorizer} from "@ag/interfaces/AG_IAuthorizer.sol";
import {PR_IPaymentProcessor} from "@pr/interfaces/PR_IPaymentProcessor.sol";
import {CP_IProtocolAdmin} from "@cp/interfaces/CP_IProtocolAdmin.sol";

contract CP_WorkflowCoordinatorExposed is CP_IWorkflowCoordinator {
    IERC20 public token;
    PR_IPaymentProcessor public paymentProcessor;
    VM_IVaultManager public fundingManager;
    CP_IProtocolAdmin public governor;

    function cancelAuthorizerUpdate(AG_IAuthorizer authorizer_) external {}

    function cancelPaymentProcessorUpdate(PR_IPaymentProcessor paymentProcessor_)
        external {}

    function cancelFundingManagerUpdate(VM_IVaultManager fundingManager_)
        external {}

    function cancelModuleUpdate(address module) external {}

    function initiateAddModuleWithTimelock(address module) external {}

    function initiateRemoveModuleWithTimelock(address module) external {}

    function executeAddModule(address module) external {}

    function executeRemoveModule(address module) external {}

    function isModule(address module) external view returns (bool) {}

    function listModules() external view returns (address[] memory) {}

    function modulesSize() external view returns (uint8) {}

    function grantRole(bytes32 role, address account) external {}

    function revokeRole(bytes32 role, address account) external {}

    function renounceRole(address module, bytes32 role) external {}

    function hasRole(address module, bytes32 role, address account)
        external
        returns (bool)
    {}

    function init(
        uint,
        address,
        address[] calldata,
        VM_IVaultManager,
        AG_IAuthorizer,
        PR_IPaymentProcessor,
        CP_IProtocolAdmin
    ) external {}

    function initiateSetAuthorizerWithTimelock(AG_IAuthorizer authorizer_)
        external {}

    function initiateSetFundingManagerWithTimelock(VM_IVaultManager fundingManager_)
        external {}

    function initiateSetPaymentProcessorWithTimelock(PR_IPaymentProcessor paymentProcessor_)
        external {}

    function executeSetAuthorizer(AG_IAuthorizer authorizer_) external {}

    function executeSetFundingManager(VM_IVaultManager fundingManager_)
        external
    {
        fundingManager = fundingManager_;
    }

    function executeSetPaymentProcessor(PR_IPaymentProcessor paymentProcessor_)
        external
    {
        paymentProcessor = paymentProcessor_;
    }

    function orchestratorId() external view returns (uint) {}

    function authorizer() external view returns (AG_IAuthorizer) {}

    function version() external pure returns (string memory) {}

    function manager() external view returns (address) {}

    function verifyAddressIsPaymentProcessor(address paymentProcessorAddress)
        external
        view
        returns (bool)
    {}

    function verifyAddressIsRecurringPaymentManager(address recurringPaymentManager)
        external
        view
        returns (bool)
    {}

    function verifyAddressIsFundingManager(address fundingManagerAddress)
        external
        view
        returns (bool)
    {}

    function verifyAddressIsAuthorizerModule(address authModule)
        external
        view
        returns (bool)
    {}

    function isTrustedForwarder(address forwarder)
        external
        view
        returns (bool)
    {}

    function trustedForwarder() external view returns (address) {}

    //-------------------------------------------------------------------
    // Mock Helper Functions
    function setToken(IERC20 token_) external {
        token = token_;
    }
}
