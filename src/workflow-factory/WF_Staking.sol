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
import {WF_IStaking} from "@wf/interfaces/WF_IStaking.sol";
import {PR_IStakingClient} from "@pr/interfaces/PR_IStakingClient.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title   Mosaic Staking Factory
 *
 * @notice  Factory contract for creating staking workflows with configurable
 *          staking and reward tokens.
 *
 * @dev     Extends {CP_Module} to create orchestrators with staking functionality.
 *          Each workflow includes a funding manager, authorizer, payment processor,
 *          and staking module.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract WF_Staking is WF_IStaking, CP_Module {
    //--------------------------------------------------------------------------
    // Storage

    /// @dev The CoordinatorFactory used for creating workflows.
    CP_ICoordinatorFactory public coordinatorFactory;

    /// @dev Metadata for the Staking module.
    CP_IModule.Metadata public stakingMetadata;

    /// @dev Metadata for the Authorizer module.
    CP_IModule.Metadata public authorizerMetadata;

    /// @dev Metadata for the Funding Manager module.
    CP_IModule.Metadata public fundingManagerMetadata;

    /// @dev Metadata for the Payment Processor module.
    CP_IModule.Metadata public paymentProcessorMetadata;

    //--------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData_
    ) external virtual override(CP_Module) initializer {
        __WF_Staking_Init(
            orchestrator_, metadata, abi.decode(configData_, (address))
        );
    }

    function __WF_Staking_Init(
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
        stakingMetadata = CP_IModule.Metadata(
            1, 0, 0, "https://github.com/33audits/mosaic", "PR_StakingClient"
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
        return interfaceId == type(WF_IStaking).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Public Functions

    /// @inheritdoc WF_IStaking
    function createStakingWorkflow(StakingConfig memory config)
        public
        virtual
        returns (CP_IWorkflowCoordinator orchestrator)
    {
        address creator = _msgSender();

        // Validate configuration
        _validateConfig(config);

        // Create workflow configuration
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        // Required modules
        CP_ICoordinatorFactory.ModuleConfig memory fundingConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: fundingManagerMetadata,
                configData: abi.encode(config.rewardToken)
            });

        CP_ICoordinatorFactory.ModuleConfig memory authConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: authorizerMetadata, configData: abi.encode(creator)
            });

        CP_ICoordinatorFactory.ModuleConfig memory paymentConfig =
            CP_ICoordinatorFactory.ModuleConfig({
                metadata: paymentProcessorMetadata, configData: bytes("")
            });

        // Staking module as optional module
        CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules =
            new CP_ICoordinatorFactory.ModuleConfig[](1);

        optionalModules[0] = CP_ICoordinatorFactory.ModuleConfig({
            metadata: stakingMetadata,
            configData: abi.encode(config.stakingToken)
        });

        // Create the orchestrator
        orchestrator = coordinatorFactory.createOrchestrator(
            workflowConfig,
            fundingConfig,
            authConfig,
            paymentConfig,
            optionalModules
        );

        address stakingModule = L_DependencyReceiver.findModuleByInterface(
            orchestrator, type(PR_IStakingClient).interfaceId
        );

        emit StakingWorkflowCreated(
            address(orchestrator),
            creator,
            stakingModule,
            config.stakingToken,
            config.rewardToken
        );

        return orchestrator;
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @dev Validates the staking configuration.
    /// @param config The configuration to validate.
    function _validateConfig(StakingConfig memory config) internal pure {
        if (config.stakingToken == address(0)) {
            revert WF_Staking__InvalidStakingToken();
        }
        if (config.rewardToken == address(0)) {
            revert WF_Staking__InvalidRewardToken();
        }
    }
}
