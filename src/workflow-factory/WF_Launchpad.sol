// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    VM_IQuadraticLaunchpad
} from "@vm/interfaces/VM_IQuadraticLaunchpad.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {WF_ILaunchpad} from "@wf/interfaces/WF_ILaunchpad.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {T_Issuance} from "@token/T_Issuance.sol";
import {
    PR_ILaunchpadCoordinatorBuilder
} from "@pr/interfaces/PR_ILaunchpadCoordinatorBuilder.sol";
import {B_DependencyReceiver} from "@base/B_DependencyReceiver.sol";
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {VM_IMultiAssetVault} from "@vm/interfaces/VM_IMultiAssetVault.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title   Mosaic Launchpad Bonding Curve Factory
 *
 * @notice  Factory contract for creating bonding curve workflows with staking
 *          confirmation mechanism. Users must stake a minimum amount and confirm
 *          their staking before they can create a bonding curve workflow.
 *
 * @dev     Extends {CP_Module} and implements {PR_IExpectingPaymentCallback} to handle
 *          staking confirmations. Uses delegatecall to create orchestrators with
 *          custom sender context, ensuring proper workflow creation.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract WF_Launchpad is WF_ILaunchpad, B_DependencyReceiver, CP_Module {
    //--------------------------------------------------------------------------
    // Storage

    /// @dev    The address of the OrchestratorFactory used for creating workflows.
    address public orchestratorFactory;

    /// @dev    The BC config builder address.
    address public bcOrchestratorBuilder;

    //--------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData_
    ) external virtual override(CP_Module) initializer {
        __WF_Launchpad_Init(
            orchestrator_, metadata, abi.decode(configData_, (address))
        );
    }

    function __WF_Launchpad_Init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        address orchestratorFactory_
    ) public onlyInitializing {
        __Module_init(orchestrator_, metadata);
        orchestratorFactory = orchestratorFactory_;

        if (orchestratorFactory == address(0)) {
            revert Module__InvalidAddress();
        }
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
        return interfaceId == type(WF_ILaunchpad).interfaceId
            || interfaceId == type(B_IDependencyReceiver).interfaceId
            || super.supportsInterface(interfaceId);
    }

    /// @inheritdoc B_DependencyReceiver
    function _getDependencyInterfaceIds(uint8 extraSize_)
        internal
        view
        virtual
        override
        returns (bytes4[] memory interfaceIds, uint8 writeIndex)
    {
        (interfaceIds, writeIndex) =
            super._getDependencyInterfaceIds(extraSize_ + 1);
        interfaceIds[writeIndex] =
        type(PR_ILaunchpadCoordinatorBuilder).interfaceId;
        writeIndex++;
    }

    /// @inheritdoc B_DependencyReceiver
    function _supplyDependencies(address[] memory dependencies_)
        internal
        virtual
        override
        returns (uint8 readIndex)
    {
        readIndex = super._supplyDependencies(dependencies_);
        bcOrchestratorBuilder = dependencies_[readIndex];
        readIndex++;
    }

    //--------------------------------------------------------------------------
    // Public Functions

    /// @notice Creates a bonding curve workflow with the specified parameters.
    /// @dev    Creates a new orchestrator with funding manager, authorizer, and payment processor.
    /// @param  threshold The threshold for the bonding curve.
    /// @param  vaultAllocationBps Vault allocation in basis points (e.g., 5000 = 50%).
    /// @param  strategyExecutorAddress The address of the strategy executor.
    /// @param  bondingCurveParams The parameters of the bonding curve.
    /// @param  issuanceTokenParams The parameters for the issuance token.
    /// @return orchestrator The orchestrator instance.
    /// @return issuanceToken The issuance token instance.
    function createWorkflow(
        uint threshold,
        uint vaultAllocationBps,
        address strategyExecutorAddress,
        PR_ILaunchpadCoordinatorBuilder
                .BondingCurveParams memory bondingCurveParams,
        IssuanceTokenParams memory issuanceTokenParams
    )
        public
        virtual
        returns (CP_IWorkflowCoordinator orchestrator, T_Issuance issuanceToken)
    {
        if (bcOrchestratorBuilder == address(0)) {
            revert WF_Launchpad__OrchestratorBuilderNotSet();
        }

        address creator = _msgSender();

        _validateWorkflowParams(threshold, issuanceTokenParams.maxSupply);

        issuanceToken = _deployIssuanceToken(issuanceTokenParams);

        orchestrator = PR_ILaunchpadCoordinatorBuilder(bcOrchestratorBuilder)
            .createOrchestrator(
                creator,
                threshold,
                bondingCurveParams,
                issuanceTokenParams.maxSupply,
                vaultAllocationBps,
                address(issuanceToken),
                strategyExecutorAddress,
                orchestratorFactory
            );

        address fundingManager = address(orchestrator.fundingManager());

        issuanceToken.setMinter(fundingManager, true);
        issuanceToken.setMinter(address(this), false);

        VM_IQuadraticLaunchpad(fundingManager)
            .setVault(
                L_DependencyReceiver.findModuleByInterface(
                    orchestrator, type(VM_IMultiAssetVault).interfaceId
                )
            );

        emit BondingCurveCreated(address(orchestrator), creator);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    function _validateWorkflowParams(uint threshold, uint maxSupply)
        internal
        pure
    {
        // Validate threshold
        if (threshold < 2000) {
            revert WF_ILaunchpad.WF_Launchpad__InvalidThreshold();
        }

        // Validate issuance token parameters
        if (maxSupply == 0) {
            revert WF_ILaunchpad.WF_Launchpad__InvalidMaxSupply();
        }
    }

    function _deployIssuanceToken(IssuanceTokenParams memory params)
        internal
        returns (T_Issuance issuanceToken)
    {
        // Deploy issuance token
        issuanceToken = new T_Issuance(
            params.name, params.symbol, params.decimals, params.maxSupply
        );
        issuanceToken.setMinter(address(this), true);
    }
}
