// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {L_Metadata} from "@lib/L_Metadata.sol";

import {
    CP_IModuleFactory,
    CP_IBeacon,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IModuleFactory.sol";

import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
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

import {Clones} from "@oz/proxy/Clones.sol";

contract CP_ModuleFactoryMock is CP_IModuleFactory {
    CP_IBeacon private _beacon;

    uint public howManyCalls;

    address public governor = address(0x999999);
    address public reverter = address(0x111111);

    CP_ICoordinatorFactory.WorkflowConfig public givenWorkflowConfig;

    CP_IModule.Metadata fundingManagerMetadata = CP_IModule.Metadata(
        1, 0, 0, "https://fundingmanager.com", "FundingManager"
    );

    CP_IModule.Metadata authorizerMetadata =
        CP_IModule.Metadata(1, 0, 0, "https://authorizer.com", "Authorizer");

    CP_IModule.Metadata paymentProcessorMetadata = CP_IModule.Metadata(
        1, 1, 0, "https://paymentprocessor.com", "PR_SimplePaymentProcessor"
    );

    function createAndInitModule(
        CP_IModule.Metadata memory metadata,
        CP_IWorkflowCoordinator,
        bytes memory,
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig
    ) external returns (address) {
        givenWorkflowConfig = workflowConfig;
        if (
            L_Metadata.identifier(metadata)
                == L_Metadata.identifier(fundingManagerMetadata)
        ) {
            return address(new VM_VaultManagerMock());
        } else if (
            L_Metadata.identifier(metadata)
                == L_Metadata.identifier(authorizerMetadata)
        ) {
            return address(new AG_AuthorizerMock());
        } else if (
            L_Metadata.identifier(metadata)
                == L_Metadata.identifier(paymentProcessorMetadata)
        ) {
            return address(new PR_PaymentProcessorMock());
        } else {
            return address(new CP_ModuleMock());
        }
    }

    function createModuleProxy(
        CP_IModule.Metadata memory,
        CP_IWorkflowCoordinator,
        CP_ICoordinatorFactory.WorkflowConfig memory
    ) external returns (address) {
        return Clones.clone(address(new CP_ModuleMock()));
    }

    function getBeaconAndId(CP_IModule.Metadata memory metadata)
        external
        view
        returns (CP_IBeacon, bytes32)
    {
        return (_beacon, L_Metadata.identifier(metadata));
    }

    function getOrchestratorOfProxy(
        address /*proxy*/
    )
        external
        view
        returns (address)
    {
        // we return msg.sender here, because this is just a mocked factory.
        // this means, that when we are using this, we are not actually testing the
        // real functionality of the factory, but of another contract.
        // the calling contract (ModuleManager) expects the returned address to be
        // itself, if the module proxy was created for it properly.
        return msg.sender;
    }

    function registerMetadata(CP_IModule.Metadata memory, CP_IBeacon) external {
        howManyCalls++;
    }
}
