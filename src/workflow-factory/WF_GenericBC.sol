// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";
import {WF_IGenericBC} from "@wf/interfaces/WF_IGenericBC.sol";
import {B_IBondingCurve} from "@base/interfaces/B_IBondingCurve.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// External Implementations
import {T_Issuance} from "@token/T_Issuance.sol";

// External Dependencies
import {Ownable2Step} from "@oz/access/Ownable2Step.sol";
import {Ownable} from "@oz/access/Ownable.sol";
import {ERC2771Context, Context} from "@oz/metatx/ERC2771Context.sol";

/**
 * @title   Mosaic PIM Workflow Factory
 *
 * @notice  Facilitates the creation and configuration and setup of PIM workflows, including the deployment of
 *          bonding curves and  issuance tokens. It also provides functionalities for updating fee recipients and
 *          withdrawing fees from bonding  curves.
 *
 * @dev     An owned factory for deploying PIM workflows. Deploying the PIM workflow includes:
 *          - Deploying the bonding curve and issuance token.
 *          - Enable bonding curve to mint issuance token.
 *          - Transfer initial collateral supply from msg.sender to bonding curve and mint issuance token to recipient.
 *          - If applicable make first purchase.
 *          - If flag is set, renounce admin role by setting factory as admin.
 *
 * @custom:security-contact security@mosaic.build
 *                          For any security concerns or findings, please refer to our Security Policy at
 *                          mosaic.build/security or email us directly.
 *
 * @custom:author Mosaic
 */
contract WF_GenericBC is Ownable2Step, ERC2771Context, WF_IGenericBC {
    //--------------------------------------------------------------------------
    // State Variables

    /// @dev	store address of {CP_CoordinatorFactory}.
    address public orchestratorFactory;

    /// @dev	mapping of Funding Manager address to `feeRecipient` address.
    mapping(address fundingManager => address feeRecipient) private
        _pimFeeRecipients;

    //--------------------------------------------------------------------------
    // Modifiers

    /// @dev	Modifier to guarantee the caller is the fee recipient for the given funding manager.
    modifier onlyPimFeeRecipient(address fundingManager) {
        if (_msgSender() != _pimFeeRecipients[fundingManager]) {
            revert WF_GenericBC__OnlyPimFeeRecipient();
        }
        _;
    }

    //--------------------------------------------------------------------------
    // Constructor

    constructor(
        address _orchestratorFactory,
        address _owner,
        address _trustedForwarder
    ) Ownable(_owner) ERC2771Context(_trustedForwarder) {
        orchestratorFactory = _orchestratorFactory;
    }

    //--------------------------------------------------------------------------
    // Public Mutating Functions

    /// @inheritdoc WF_IGenericBC
    function createPIMWorkflow(
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig,
        CP_ICoordinatorFactory.ModuleConfig memory paymentProcessorConfig,
        CP_ICoordinatorFactory.ModuleConfig[] memory moduleConfigs,
        WF_IGenericBC.PIMConfig memory PIMConfig
    )
        external
        returns (CP_IWorkflowCoordinator orchestrator, T_Issuance issuanceToken)
    {
        // deploy issuance token
        issuanceToken = new T_Issuance(
            PIMConfig.issuanceTokenParams.name,
            PIMConfig.issuanceTokenParams.symbol,
            PIMConfig.issuanceTokenParams.decimals,
            PIMConfig.issuanceTokenParams.maxSupply
        );
        issuanceToken.setMinter(address(this), true);

        // assemble fundingManager config, authorizer config and deploy orchestrator
        CP_ICoordinatorFactory.ModuleConfig memory fundingManagerConfig =
            CP_ICoordinatorFactory.ModuleConfig(
                PIMConfig.fundingManagerMetadata,
                abi.encode(
                    address(issuanceToken),
                    PIMConfig.bcProperties,
                    PIMConfig.collateralToken
                )
            );
        CP_ICoordinatorFactory.ModuleConfig memory authorizerConfig =
            CP_ICoordinatorFactory.ModuleConfig(
                PIMConfig.authorizerMetadata, abi.encode(address(this))
            );
        orchestrator = CP_ICoordinatorFactory(orchestratorFactory)
            .createOrchestrator(
                workflowConfig,
                fundingManagerConfig,
                authorizerConfig,
                paymentProcessorConfig,
                moduleConfigs
            );

        // get bonding curve / funding manager
        address fundingManager = address(orchestrator.fundingManager());

        // enable bonding curve to mint issuance token
        issuanceToken.setMinter(fundingManager, true);

        // transfer initial collateral supply from msg.sender to  bonding curve and mint issuance token to recipient
        _manageInitialSupplies(
            B_IBondingCurve(fundingManager),
            IERC20(PIMConfig.collateralToken),
            issuanceToken,
            PIMConfig.bcProperties.initialCollateralSupply,
            PIMConfig.bcProperties.initialIssuanceSupply,
            PIMConfig.recipient,
            PIMConfig.withInitialLiquidity
        );

        // if applicable make first purchase
        _manageInitialPurchase(
            B_IBondingCurve(fundingManager),
            IERC20(PIMConfig.collateralToken),
            PIMConfig.firstCollateralIn,
            PIMConfig.recipient
        );

        // disable factory to mint issuance token
        issuanceToken.setMinter(address(this), false);

        // if isRenouncedToken flag is set burn owner role, else transfer ownership to specified admin
        if (PIMConfig.isRenouncedIssuanceToken) {
            _transferTokenOwnership(issuanceToken, address(0));
        } else {
            _transferTokenOwnership(issuanceToken, PIMConfig.admin);
        }

        // if isRenouncedWorkflow flag is set factory keeps admin rights over workflow, else transfer admin rights to
        // specified admin
        if (PIMConfig.isRenouncedWorkflow) {
            // record the admin as fee recipient eligible to claim buy/sell fees
            _pimFeeRecipients[fundingManager] = PIMConfig.admin;
        } else {
            _transferWorkflowAdminRights(orchestrator, PIMConfig.admin);
        }

        emit WF_IGenericBC.PIMWorkflowCreated(
            fundingManager,
            address(issuanceToken),
            _msgSender(),
            PIMConfig.recipient,
            PIMConfig.isRenouncedIssuanceToken,
            PIMConfig.isRenouncedWorkflow
        );

        return (orchestrator, issuanceToken);
    }

    //--------------------------------------------------------------------------
    // Permissioned Functions

    /// @inheritdoc WF_IGenericBC
    function withdrawPimFee(address fundingManager, address to)
        external
        onlyPimFeeRecipient(fundingManager)
    {
        uint amount = B_IBondingCurve(fundingManager)
            .projectCollateralFeeCollected();
        B_IBondingCurve(fundingManager).withdrawProjectCollateralFee(to, amount);
        emit WF_IGenericBC.PimFeeClaimed(_msgSender(), amount);
    }

    /// @inheritdoc WF_IGenericBC
    function transferPimFeeEligibility(address fundingManager, address to)
        external
        onlyPimFeeRecipient(fundingManager)
    {
        _pimFeeRecipients[fundingManager] = to;
        emit WF_IGenericBC.PimFeeRecipientUpdated(_msgSender(), to);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    function _manageInitialSupplies(
        B_IBondingCurve fundingManager,
        IERC20 collateralToken,
        T_Issuance issuanceToken,
        uint initialCollateralSupply,
        uint initialIssuanceSupply,
        address recipient,
        bool withInitialLiquidity
    ) private {
        if (withInitialLiquidity) {
            // collateral token is paid for by the msg.sender
            collateralToken.transferFrom(
                _msgSender(), address(fundingManager), initialCollateralSupply
            );
            // issuance token is minted to the the specified recipient
            issuanceToken.mint(recipient, initialIssuanceSupply);
        } else {
            // issuance token is minted to the burn address
            issuanceToken.mint(address(0xDEAD), initialIssuanceSupply);
        }
    }

    function _manageInitialPurchase(
        B_IBondingCurve fundingManager,
        IERC20 collateralToken,
        uint firstCollateralIn,
        address recipient
    ) private {
        // transfer initial collateral amount from deployer to factory
        collateralToken.transferFrom(
            _msgSender(), address(this), firstCollateralIn
        );

        // set allowance for curve to spend factory's tokens
        collateralToken.approve(address(fundingManager), firstCollateralIn);

        // make first purchase
        B_IBondingCurve(fundingManager).buyFor(recipient, firstCollateralIn, 1);
    }

    function _transferTokenOwnership(T_Issuance issuanceToken, address newAdmin)
        private
    {
        if (newAdmin == address(0)) {
            issuanceToken.renounceOwnership();
        } else {
            issuanceToken.transferOwnership(newAdmin);
        }
    }

    function _transferWorkflowAdminRights(
        CP_IWorkflowCoordinator orchestrator,
        address newAdmin
    ) private {
        bytes32 adminRole = orchestrator.authorizer().getAdminRole();
        // if renounced flag is set, add zero address as admin (because workflow must have at least one admin set)
        orchestrator.authorizer().grantRole(adminRole, newAdmin);
        // and revoke admin role from factory
        orchestrator.authorizer().revokeRole(adminRole, address(this));
    }

    //--------------------------------------------------------------------------
    // ERC2771 Context

    /// Needs to be overridden, because they are imported via the Ownable2Step as well.
    function _msgSender()
        internal
        view
        virtual
        override(ERC2771Context, Context)
        returns (address sender)
    {
        return ERC2771Context._msgSender();
    }

    /// Needs to be overridden, because they are imported via the Ownable2Step as well.
    function _msgData()
        internal
        view
        virtual
        override(ERC2771Context, Context)
        returns (bytes calldata)
    {
        return ERC2771Context._msgData();
    }

    function _contextSuffixLength()
        internal
        view
        virtual
        override(ERC2771Context, Context)
        returns (uint)
    {
        return ERC2771Context._contextSuffixLength();
    }
}
