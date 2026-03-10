// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {CP_Module} from "@cp/CP_Module.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {WF_IKPIRewarder} from "@wf/interfaces/WF_IKPIRewarder.sol";
import {PR_IKPIRewarderClient} from "@pr/interfaces/PR_IKPIRewarderClient.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title   Mosaic KPI Rewarder Workflow Factory
 *
 * @notice  Factory contract for creating KPI-based reward workflows.
 *          Creates orchestrators with PR_KPIRewarderClient modules for
 *          distributing rewards based on Key Performance Indicators.
 *
 * @dev     Extends {CP_Module} to integrate with the Mosaic workflow system.
 *          Uses the CoordinatorFactory to create new orchestrators with
 *          the required modules (KPIRewarder, Authorizer, FundingManager,
 *          PaymentProcessor).
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract WF_KPIRewarder is WF_IKPIRewarder, CP_Module {
    //--------------------------------------------------------------------------
    // Storage

    /// @dev    The CoordinatorFactory used for creating workflows.
    CP_ICoordinatorFactory public coordinatorFactory;

    /// @dev    Metadata for the KPI Rewarder module.
    CP_IModule.Metadata public kpiRewarderMetadata;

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
        __WF_KPIRewarder_Init(
            orchestrator_, metadata, abi.decode(configData, (address))
        );
    }

    function __WF_KPIRewarder_Init(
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
        kpiRewarderMetadata = CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_KPIRewarderClient"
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
        return interfaceId == type(WF_IKPIRewarder).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Public Functions

    /// @notice Creates a KPI-based reward workflow with the specified parameters.
    /// @dev    Creates a new orchestrator with funding manager, authorizer, payment processor,
    ///         and KPI rewarder modules.
    /// @param  config The configuration for the KPI workflow.
    /// @return orchestrator The address of the created orchestrator.
    /// @return kpiRewarder The address of the KPI rewarder module.
    function createKPIWorkflow(KPIWorkflowConfig calldata config)
        external
        virtual
        returns (address orchestrator, address kpiRewarder)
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
                configData: abi.encode(config.rewardToken)
            });

        CP_ICoordinatorFactory.ModuleConfig memory paymentConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: paymentProcessorMetadata, configData: bytes("")
            });

        // KPI Rewarder as optional module
        CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules =
            new CP_ICoordinatorFactory.ModuleConfig[](1);

        optionalModules[0] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: kpiRewarderMetadata,
            configData: abi.encode(
                config.stakingToken,
                config.oracleCurrency,
                config.defaultBond,
                config.optimisticOracle,
                config.assertionLiveness
            )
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

        // Get the KPI Rewarder module
        kpiRewarder = L_DependencyReceiver.findModuleByInterface(
            newOrchestrator, type(PR_IKPIRewarderClient).interfaceId
        );

        emit KPIWorkflowCreated(
            newOrchestrator.orchestratorId(),
            orchestrator,
            kpiRewarder,
            creator,
            config.stakingToken
        );
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @notice Validates the workflow parameters.
    /// @param  config The configuration to validate.
    function _validateWorkflowParams(KPIWorkflowConfig calldata config)
        internal
        pure
    {
        if (config.stakingToken == address(0)) {
            revert WF_KPIRewarder__InvalidStakingToken();
        }

        if (config.rewardToken == address(0)) {
            revert WF_KPIRewarder__InvalidRewardToken();
        }

        if (config.oracleCurrency == address(0)) {
            revert WF_KPIRewarder__InvalidOracleCurrency();
        }

        if (config.optimisticOracle == address(0)) {
            revert WF_KPIRewarder__InvalidOptimisticOracle();
        }

        if (config.assertionLiveness == 0) {
            revert WF_KPIRewarder__InvalidAssertionLiveness();
        }
    }
}
