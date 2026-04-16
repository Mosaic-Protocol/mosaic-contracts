// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    PR_IPaymentProcessor,
    B_IPaymentClient
} from "@pr/interfaces/PR_IPaymentProcessor.sol";

// Internal Dependencies
import {ERC165Upgradeable, CP_Module} from "@cp/CP_Module.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// External Libraries
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

/**
 * @title   Mosaic Simple Payment Processor
 *
 * @notice  Manages ERC20 payment processing for modules within the Mosaic
 *          that are compliant with the {B_IPaymentClient} interface.
 *
 * @dev     Inherits {CP_Module} and implements {PR_IPaymentProcessor} to handle payment
 *          orders from registered modules, ensuring only eligible modules can initiate
 *          payments. Utilizes {SafeERC20} for secure token transfers.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract PR_SimplePaymentProcessor is CP_Module, PR_IPaymentProcessor {
    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(PR_IPaymentProcessor).interfaceId
            || super.supportsInterface(interfaceId);
    }

    using SafeERC20 for IERC20;

    //--------------------------------------------------------------------------
    // Modifiers

    /// @dev    Checks that the caller is an active module.
    modifier onlyModule() {
        if (!orchestrator().isModule(_msgSender())) {
            revert Module__PaymentProcessor__OnlyCallableByModule();
        }
        _;
    }

    /// @dev    Checks that the client is calling for itself.
    modifier validClient(B_IPaymentClient client) {
        if (_msgSender() != address(client)) {
            revert Module__PaymentProcessor__CannotCallOnOtherClientsOrders();
        }
        _;
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @dev    Tracks all payments that could not be made to the paymentReceiver due to any reason.
    /// @dev	paymentClient => token address => paymentReceiver => unclaimable Amount.
    mapping(address => mapping(address => mapping(address => uint))) internal
        unclaimableAmountsForRecipient;

    /// @dev    Gap for possible future upgrades.
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory /*configData*/
    ) external override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
    }

    //--------------------------------------------------------------------------
    // PR_IPaymentProcessor Functions

    /// @inheritdoc PR_IPaymentProcessor
    function processPayments(B_IPaymentClient client)
        external
        onlyModule
        validClient(client)
    {
        // Collect outstanding orders and their total token amount.
        B_IPaymentClient.PaymentOrder[] memory orders;

        (orders,,) = client.collectPaymentOrders();

        // Transfer tokens from {B_IPaymentClient} to order recipients.
        address recipient;
        uint amount;
        uint len = orders.length;
        for (uint i; i < len; ++i) {
            recipient = orders[i].recipient;
            address token_ = orders[i].paymentToken;
            amount = orders[i].amount;

            emit PaymentOrderProcessed(
                address(client),
                recipient,
                address(token_),
                amount,
                orders[i].originChainId,
                orders[i].targetChainId,
                orders[i].flags,
                orders[i].data
            );

            // For fee-on-transfer tokens, measure actual received amount
            uint balanceBefore = IERC20(token_).balanceOf(recipient);
            (bool success, bytes memory data) = token_.call(
                abi.encodeWithSelector(
                    IERC20(token_).transferFrom.selector,
                    address(client),
                    recipient,
                    amount
                )
            );

            // If call was success
            if (
                success && (data.length == 0 || abi.decode(data, (bool)))
                    && token_.code.length != 0
            ) {
                // Use actual received amount for accounting (handles fee-on-transfer)
                uint receivedAmount = IERC20(token_).balanceOf(recipient) - balanceBefore;
                emit TokensReleased(recipient, token_, receivedAmount);

                // Make sure to let paymentClient know that receivedAmount doesnt have to be stored anymore
                client.amountPaid(token_, receivedAmount);
            } else {
                emit UnclaimableAmountAdded(
                    address(client), token_, recipient, amount
                );
                // Adds the walletId to the array of unclaimable wallet ids

                unclaimableAmountsForRecipient[
                        address(client)
                    ][token_][recipient] += amount;
            }
        }
    }

    /// @inheritdoc PR_IPaymentProcessor
    function cancelRunningPayments(B_IPaymentClient client)
        external
        view
        onlyModule
        validClient(client)
    {
        // Since we pay out on processing, this function does nothing
        return;
    }

    /// @inheritdoc PR_IPaymentProcessor
    function unclaimable(address client, address token, address paymentReceiver)
        public
        view
        returns (uint amount)
    {
        return unclaimableAmountsForRecipient[client][token][paymentReceiver];
    }

    /// @inheritdoc PR_IPaymentProcessor
    function claimPreviouslyUnclaimable(
        address client,
        address token,
        address receiver
    ) external {
        if (unclaimable(client, token, _msgSender()) == 0) {
            revert Module__PaymentProcessor__NothingToClaim(
                client, _msgSender()
            );
        }

        _claimPreviouslyUnclaimable(client, token, receiver);
    }

    /// @inheritdoc PR_IPaymentProcessor
    function validPaymentOrder(B_IPaymentClient.PaymentOrder memory order)
        external
        view
        returns (bool)
    {
        return _validPaymentReceiver(order.recipient)
            && _validTotal(order.amount)
            && _validPaymentToken(order.paymentToken)
            && _validOriginAndTargetChain(
            order.originChainId, order.targetChainId
        );
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @notice used to claim the unclaimable amount of a particular `paymentReceiver` for a given payment client.
    /// @param  client address of the payment client.
    /// @param  token address of the payment token.
    /// @param  paymentReceiver address of the paymentReceiver for which the unclaimable amount will be claimed.
    function _claimPreviouslyUnclaimable(
        address client,
        address token,
        address paymentReceiver
    ) internal {
        // get amount

        address sender = _msgSender();
        // copy value over
        uint amount = unclaimableAmountsForRecipient[client][token][sender];
        // Delete the field
        delete unclaimableAmountsForRecipient[client][token][sender];

        // Make sure to let paymentClient know that amount doesnt have to be stored anymore
        B_IPaymentClient(client).amountPaid(token, amount);

        // Call has to succeed otherwise no state change
        IERC20(token).safeTransferFrom(client, paymentReceiver, amount);

        emit TokensReleased(paymentReceiver, address(token), amount);
    }

    /// @notice Validate address input.
    /// @param  addr Address to validate.
    /// @return True if address is valid.
    function _validPaymentReceiver(address addr) internal view returns (bool) {
        return !(addr == address(0) || addr == _msgSender()
                || addr == address(this) || addr == address(orchestrator())
                || addr == address(orchestrator().fundingManager().token()));
    }

    /// @notice Validate uint total amount input.
    /// @param  _total uint to validate.
    /// @return True if uint is valid.
    function _validTotal(uint _total) internal pure returns (bool) {
        return !(_total == 0);
    }

    /// @notice Validate payment token input.
    /// @param  _token Address of the token to validate.
    /// @return True if address is valid.
    function _validPaymentToken(address _token) internal view returns (bool) {
        // Basic sanity check that the address has code and supports the ERC20
        // balanceOf interface. Using high-level interface call (view-safe) instead
        // of low-level call to enable this function to be `view`, which allows
        // off-chain simulation of payment orders without gas cost.
        return _token.code.length != 0
            && IERC20(_token).balanceOf.selector != bytes4(0);
    }

    function _validOriginAndTargetChain(
        uint originChainId_,
        uint targetChainId_
    ) internal view returns (bool) {
        return ((originChainId_ == targetChainId_)
                && (originChainId_ == block.chainid));
    }
}
