// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {B_ModuleManager, B_IModuleManager} from "@base/B_ModuleManager.sol";
import {CP_WorkflowCoordinator} from "@cp/CP_WorkflowCoordinator.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {AG_IAuthorizer} from "@ag/interfaces/AG_IAuthorizer.sol";
import {PR_IPaymentProcessor} from "@pr/interfaces/PR_IPaymentProcessor.sol";

contract CP_WorkflowCoordinatorMock is CP_WorkflowCoordinator {
    bool connectToTrustedForwarder = false;
    bool public interceptData;

    constructor(address _trustedForwarder)
        CP_WorkflowCoordinator(_trustedForwarder)
    {}

    function flipConnectToTrustedForwarder() external {
        connectToTrustedForwarder = !connectToTrustedForwarder;
    }

    function isTrustedForwarder(address _forwarder)
        public
        view
        virtual
        override(CP_WorkflowCoordinator)
        returns (bool)
    {
        if (connectToTrustedForwarder) {
            return super.isTrustedForwarder(_forwarder);
        } else {
            return false;
        }
    }

    function setInterceptData(bool b) external {
        interceptData = b;
    }

    // Helper method to set funding manager for testing
    function setFundingManager(address fundingManager_) external {
        fundingManager = VM_IVaultManager(fundingManager_);
    }

    // Helper method to set authorizer for testing
    function setAuthorizer(address authorizer_) external {
        authorizer = AG_IAuthorizer(authorizer_);
    }

    // Helper method to set payment processor for testing
    function setPaymentProcessor(address paymentProcessor_) external {
        paymentProcessor = PR_IPaymentProcessor(paymentProcessor_);
    }

    // Helper method to add modules for testing
    function addModuleForTesting(address module) external {
        _commitAddModule(module);
    }
}
