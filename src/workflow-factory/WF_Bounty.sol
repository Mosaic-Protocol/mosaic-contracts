// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {WF_IBounty} from "@wf/interfaces/WF_IBounty.sol";
import {PR_IBountyClient} from "@pr/interfaces/PR_IBountyClient.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title   Mosaic Bounty Factory
 *
 * @notice  Factory contract for creating bounty workflows.
 *          Creates orchestrators with PR_BountyClient modules for
 *          managing bounties and claims with payment processing.
 *
 * @dev     Extends {CP_Module} to integrate with the Mosaic workflow system.
 *          Uses the CoordinatorFactory to create new orchestrators with
 *          the required modules (BountyClient, Authorizer, FundingManager,
 *          PaymentProcessor).
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract WF_Bounty is WF_IBounty, CP_Module {
    //--------------------------------------------------------------------------
    // Storage

    /// @dev    The CoordinatorFactory used for creating workflows.
    CP_ICoordinatorFactory public coordinatorFactory;

    /// @dev    Metadata for the Bounty Client module.
    CP_IModule.Metadata public bountyClientMetadata;

    /// @dev    Metadata for the Authorizer module.
    CP_IModule.Metadata public authorizerMetadata;

    /// @dev    Metadata for the Funding Manager module.
    CP_IModule.Metadata public fundingManagerMetadata;

    /// @dev    Metadata for the Payment Processor module.
    CP_IModule.Metadata public paymentProcessorMetadata;

    //--------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData
    ) external override initializer {
        __WF_Bounty_Init(
            orchestrator_, metadata, abi.decode(configData, (address))
        );
    }

    function __WF_Bounty_Init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        address coordinatorFactory_
    ) internal onlyInitializing {
        __Module_init(orchestrator_, metadata);

        if (coordinatorFactory_ == address(0)) {
            revert Module__InvalidAddress();
        }

        coordinatorFactory = CP_ICoordinatorFactory(coordinatorFactory_);

        // Set default metadata for modules
        bountyClientMetadata = CP_IModule.Metadata(
            1, 0, 0, "https://github.com/33audits/mosaic", "PR_BountyClient"
        );
        authorizerMetadata = CP_IModule.Metadata(
            1, 0, 0, "https://github.com/33audits/mosaic", "AG_Roles"
        );
        fundingManagerMetadata = CP_IModule.Metadata(
            1, 0, 0, "https://github.com/33audits/mosaic", "VM_DepositVault"
        );
        paymentProcessorMetadata = CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_SimplePaymentProcessor"
        );
    }

    //--------------------------------------------------------------------------
    // Introspection

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(WF_IBounty).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Public Functions

    /// @notice Creates a bounty workflow with the specified parameters.
    /// @dev    Creates a new orchestrator with funding manager, authorizer, payment processor,
    ///         and bounty client modules.
    /// @param  config The configuration for the bounty workflow.
    /// @return orchestrator The address of the created orchestrator.
    /// @return bountyClient The address of the bounty client module.
    function createBountyWorkflow(BountyWorkflowConfig calldata config)
        external
        virtual
        returns (address orchestrator, address bountyClient)
    {
        _validateWorkflowParams(config);

        address creator = _msgSender();

        // Workflow config
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        // Required modules
        CP_ICoordinatorFactory.ModuleConfig memory authConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: authorizerMetadata, configData: abi.encode(creator)
            });

        CP_ICoordinatorFactory.ModuleConfig memory fundingConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: fundingManagerMetadata,
                configData: abi.encode(config.paymentToken)
            });

        CP_ICoordinatorFactory.ModuleConfig memory paymentConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: paymentProcessorMetadata, configData: bytes("")
            });

        // Bounty Client as optional module
        CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules =
            new CP_ICoordinatorFactory.ModuleConfig[](1);

        optionalModules[0] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: bountyClientMetadata, configData: bytes("")
        });

        // Create the workflow
        CP_IWorkflowCoordinator newOrchestrator =
            coordinatorFactory.createOrchestrator(
                workflowConfig,
                fundingConfig,
                authConfig,
                paymentConfig,
                optionalModules
            );

        orchestrator = address(newOrchestrator);

        // Get the Bounty Client module
        bountyClient = L_DependencyReceiver.findModuleByInterface(
            newOrchestrator, type(PR_IBountyClient).interfaceId
        );

        emit BountyWorkflowCreated(
            newOrchestrator.orchestratorId(),
            orchestrator,
            bountyClient,
            creator,
            config.paymentToken
        );
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @notice Validates the workflow parameters.
    /// @param  config The configuration to validate.
    function _validateWorkflowParams(BountyWorkflowConfig calldata config)
        internal
        pure
    {
        if (config.paymentToken == address(0)) {
            revert WF_Bounty__InvalidPaymentToken();
        }
    }
}
