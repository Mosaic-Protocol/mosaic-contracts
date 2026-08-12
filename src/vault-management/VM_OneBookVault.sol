// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {VM_IOneBookVault} from "@vm/interfaces/VM_IOneBookVault.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {RiskEngine} from "@vm/RiskEngine.sol";
import {Staging} from "@vm/Staging.sol";
import {VM_IVenueAdapter} from "@vm/interfaces/VM_IVenueAdapter.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// External Dependencies
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

// External Libraries
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

/**
 * @title   OneBook Collateral Vault
 *
 * @notice  Pooled USDC + internal ledger for staged prediction-market books (PRD §7.2, §8;
 *          slic vault pattern). Gates staged opens on `available >= startReserve`, and acquires
 *          the first stage's leg via the venue adapter (§6.7: only the first stage at open, no
 *          pre-credit).
 *
 * @dev     Implements {VM_IOneBookVault}. Mosaic vault-management module — see CP_Module for the
 *          init/proxy/role-authorization framework this contract plugs into.
 *
 * @custom:security-contact security@33audits.xyz
 *
 * @author  OneBook
 */
contract VM_OneBookVault is VM_IOneBookVault, CP_Module {
    using SafeERC20 for IERC20;

    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(VM_IOneBookVault).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Roles

    /// @notice Role required to call `resolve()` — a keeper/oracle relaying the venue result.
    bytes32 public constant RESOLVER_ROLE = "RESOLVER";

    //--------------------------------------------------------------------------
    // Storage

    IERC20 private _usdc;
    VM_IVenueAdapter private _adapter;

    // Pooled internal ledger (slic: vault[user].userBalance / reserved). USDC 6dp == engine ONE.
    mapping(address => uint) public balance;
    mapping(address => uint) public reserved;

    mapping(uint => Book) internal books;
    uint public nextBookId;

    /// @dev	Storage gap for future upgrades.
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Init Function

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData
    ) external override initializer {
        __Module_init(orchestrator_, metadata);

        (address usdcAddress, address adapterAddress) =
            abi.decode(configData, (address, address));
        _usdc = IERC20(usdcAddress);
        _adapter = VM_IVenueAdapter(adapterAddress);
        _usdc.forceApprove(adapterAddress, type(uint).max); // let the venue pull settled losses
    }

    //--------------------------------------------------------------------------
    // Public View Functions

    function usdc() public view returns (IERC20) {
        return _usdc;
    }

    function adapter() public view returns (VM_IVenueAdapter) {
        return _adapter;
    }

    /// @inheritdoc VM_IOneBookVault
    function available(address user) public view returns (uint) {
        return balance[user] - reserved[user];
    }

    /// @inheritdoc VM_IOneBookVault
    function bookStage(uint bookId) external view returns (uint) {
        return books[bookId].stage;
    }

    /// @inheritdoc VM_IOneBookVault
    function bookReserved(uint bookId) external view returns (uint) {
        return books[bookId].reserved;
    }

    /// @inheritdoc VM_IOneBookVault
    function bookStatus(uint bookId) external view returns (Status) {
        return books[bookId].status;
    }

    //--------------------------------------------------------------------------
    // Public Mutating Functions

    /// @inheritdoc VM_IOneBookVault
    function deposit(uint amount) external {
        address from = _msgSender();
        _usdc.safeTransferFrom(from, address(this), amount);
        balance[from] += amount;
        emit Deposit(from, amount);
    }

    /// @inheritdoc VM_IOneBookVault
    function withdraw(uint amount) external {
        address to = _msgSender();
        if (amount > available(to)) {
            revert Module__OneBookVault__InsufficientCollateral();
        }
        balance[to] -= amount;
        _usdc.safeTransfer(to, amount);
        emit Withdraw(to, amount);
    }

    /// @inheritdoc VM_IOneBookVault
    function openStaged(
        RiskEngine.Leg[] calldata plan,
        uint[] calldata resolutionTimes
    ) external returns (uint bookId) {
        if (plan.length != resolutionTimes.length) {
            revert Module__OneBookVault__ResolutionTimesLengthMismatch();
        }

        address owner = _msgSender();
        // first stage only, no pre-credit (§6.7); +buffer (§6.5)
        uint required = Staging.requiredMargin(
            plan, 0, resolutionTimes[0], block.timestamp
        );
        if (available(owner) < required) {
            revert Module__OneBookVault__InsufficientCollateral();
        }
        reserved[owner] += required;

        bookId = nextBookId++;
        Book storage book = books[bookId];
        book.owner = owner;
        book.reserved = required;
        book.status = Status.ACTIVE;
        for (uint i; i < plan.length; i++) {
            book.plan.push(plan[i]);
            book.resolutionTimes.push(resolutionTimes[i]);
        }

        _acquire(book.plan[0]); // the buy — first stage only
        emit BookOpened(bookId, owner, required);
    }

    //--------------------------------------------------------------------------
    // OnlyModuleRole Mutating Functions

    /// @inheritdoc VM_IOneBookVault
    /// @dev Win non-final -> recycle into next stage; win final -> COMPLETE; lose any -> ABORT the
    ///      whole plan (§6.7). Collateral is released/re-reserved only on realization — never
    ///      pre-credited.
    function resolve(uint bookId, bool won)
        external
        onlyModuleRole(RESOLVER_ROLE)
    {
        Book storage book = books[bookId];
        if (book.status != Status.ACTIVE) {
            revert Module__OneBookVault__BookNotActive();
        }

        int pnl = Staging.settle(book.plan[book.stage], won);
        _adapter.settle(pnl); // move real USDC to/from the venue counterparty
        _credit(book.owner, pnl); // update the internal ledger to match
        reserved[book.owner] -= book.reserved; // release the live stage's collateral

        Staging.Action action =
            Staging.onResolve(book.stage, book.plan.length, won);
        if (action == Staging.Action.OPEN_NEXT) {
            book.stage += 1;
            uint required = Staging.requiredMargin(
                book.plan,
                book.stage,
                book.resolutionTimes[book.stage],
                block.timestamp
            );
            if (available(book.owner) < required) {
                revert Module__OneBookVault__InsufficientCollateral();
            }
            reserved[book.owner] += required;
            book.reserved = required;
            _acquire(book.plan[book.stage]); // recycle into the next bet
        } else {
            book.reserved = 0;
            book.status = action == Staging.Action.COMPLETE
                ? Status.COMPLETE
                : Status.ABORTED;
        }

        emit BookResolved(bookId, won, pnl, action);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    function _acquire(RiskEngine.Leg storage leg) private {
        _adapter.acquire(leg.outcomeId, leg.side, leg.size, leg.price);
    }

    /// @dev apply signed PnL to a user's balance. Loss <= reserved <= balance, so no underflow.
    function _credit(address user, int pnl) private {
        if (pnl >= 0) balance[user] += uint(pnl);
        else balance[user] -= uint(-pnl);
    }
}
