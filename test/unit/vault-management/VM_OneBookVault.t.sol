// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Clones} from "@oz/proxy/Clones.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {ModuleTest} from "@unitTest/core-protocol/CP_ModuleTest.sol";

import {RiskEngine} from "@vm/RiskEngine.sol";
import {VM_OneBookVault} from "@vm/VM_OneBookVault.sol";
import {VM_IOneBookVault} from "@vm/interfaces/VM_IOneBookVault.sol";
import {VM_IVenueAdapter} from "@vm/interfaces/VM_IVenueAdapter.sol";

contract MockUSDC is IERC20 {
    mapping(address => uint) public balanceOf;
    mapping(address => mapping(address => uint)) public allowance;

    function mint(address to, uint a) external {
        balanceOf[to] += a;
    }

    function totalSupply() external pure returns (uint) {
        return 0;
    }

    function transferFrom(address f, address t, uint a)
        external
        returns (bool)
    {
        balanceOf[f] -= a;
        balanceOf[t] += a;
        return true;
    }

    function transfer(address t, uint a) external returns (bool) {
        balanceOf[msg.sender] -= a;
        balanceOf[t] += a;
        return true;
    }

    function approve(address, uint) external pure returns (bool) {
        return true; // mock ignores allowance
    }
}

contract MockAdapter is VM_IVenueAdapter {
    IERC20 public usdc;
    uint public calls;
    uint public lastOutcome;
    RiskEngine.Side public lastSide;
    uint public lastSize;

    constructor(IERC20 _usdc) {
        usdc = _usdc;
    }

    function acquire(uint o, RiskEngine.Side s, uint sz, uint)
        external
        returns (uint)
    {
        calls++;
        lastOutcome = o;
        lastSide = s;
        lastSize = sz;
        return sz;
    }

    // Venue counterparty: pay the vault on winnings, pull from it on losses.
    function settle(int netPnl) external {
        if (netPnl > 0) {
            usdc.transfer(msg.sender, uint(netPnl));
        } else if (netPnl < 0) {
            usdc.transferFrom(msg.sender, address(this), uint(-netPnl));
        }
    }
}

contract VM_OneBookVaultTest is ModuleTest {
    MockUSDC usdc;
    MockAdapter adapter;
    VM_OneBookVault vault;
    address alice = address(0xA11CE);

    function setUp() public {
        usdc = new MockUSDC();
        adapter = new MockAdapter(IERC20(address(usdc)));

        address impl = address(new VM_OneBookVault());
        vault = VM_OneBookVault(Clones.clone(impl));

        _setUpOrchestrator(vault);

        vault.init(
            _orchestrator,
            _METADATA,
            abi.encode(address(usdc), address(adapter))
        );
        vault.grantModuleRole(vault.RESOLVER_ROLE(), address(this)); // let the test act as the resolving keeper/oracle

        usdc.mint(alice, 1_000_000_000); // $1,000
        usdc.mint(address(adapter), 1_000_000_000); // venue counterparty liquidity
    }

    function testInit() public override {
        assertEq(address(vault.usdc()), address(usdc));
        assertEq(address(vault.adapter()), address(adapter));
    }

    function testReinitFails() public override {
        vm.expectRevert();
        vault.init(
            _orchestrator,
            _METADATA,
            abi.encode(address(usdc), address(adapter))
        );
    }

    function testSupportsInterface() public {
        assertTrue(vault.supportsInterface(type(VM_IOneBookVault).interfaceId));
    }

    // Staged plan: A = LONG 100 @0.40 (maxLoss $40), B = LONG 100 @0.25 (maxLoss $25).
    // A resolves in 12h (<=1d bucket, +200bps), B resolves in 3d (<=7d bucket, +100bps); both legs
    // are priced away from the extremes (+100bps base) -> A reserves $40 * 1.03 = $41.2,
    // B reserves $25 * 1.02 = $25.5 (§6.5 buffer, see StagingTest for the bucket math in isolation).
    function _plan() internal pure returns (RiskEngine.Leg[] memory p) {
        p = new RiskEngine.Leg[](2);
        p[0] = RiskEngine.Leg(0, RiskEngine.Side.LONG, 100, 400_000);
        p[1] = RiskEngine.Leg(1, RiskEngine.Side.LONG, 100, 250_000);
    }

    function _resolutionTimes() internal view returns (uint[] memory t) {
        t = new uint[](2);
        t[0] = block.timestamp + 12 hours;
        t[1] = block.timestamp + 3 days;
    }

    function test_deposit_creditsAvailable() public {
        vm.prank(alice);
        vault.deposit(100_000_000);
        assertEq(vault.balance(alice), 100_000_000);
        assertEq(vault.available(alice), 100_000_000);
    }

    // Withdraw sends USDC out and debits balance.
    function test_withdraw_paysOutAvailable() public {
        vm.prank(alice);
        vault.deposit(100_000_000);
        vm.prank(alice);
        vault.withdraw(40_000_000);

        assertEq(vault.balance(alice), 60_000_000);
        assertEq(usdc.balanceOf(alice), 940_000_000); // 1000 minted - 100 deposit + 40 back
    }

    // Can't withdraw collateral reserved by a live book (§8.5).
    function test_withdraw_revertsAboveAvailable() public {
        vm.prank(alice);
        vault.deposit(100_000_000);
        vm.prank(alice);
        vault.openStaged(_plan(), _resolutionTimes()); // reserves $40 -> available $60

        vm.prank(alice);
        vm.expectRevert(
            VM_IOneBookVault.Module__OneBookVault__InsufficientCollateral
            .selector
        );
        vault.withdraw(70_000_000); // > $60 available
    }

    // Full loop: deposit -> stage -> win both -> withdraw the profit.
    function test_withdraw_realizedProfit_endToEnd() public {
        vm.prank(alice);
        vault.deposit(100_000_000);
        vm.prank(alice);
        uint bookId = vault.openStaged(_plan(), _resolutionTimes());
        vault.resolve(bookId, true); // win A: +$60
        vault.resolve(bookId, true); // win B: +$75 -> balance $235, all free

        vm.prank(alice);
        vault.withdraw(235_000_000);
        assertEq(vault.balance(alice), 0);
        assertEq(usdc.balanceOf(alice), 1_135_000_000); // 1000 - 100 + 235
    }

    // $30 available < $41.2 required (maxLoss + §6.5 buffer) -> gate rejects the open.
    function test_open_revertsWhenUnderCollateralized() public {
        vm.prank(alice);
        vault.deposit(30_000_000);
        vm.prank(alice);
        vm.expectRevert(
            VM_IOneBookVault.Module__OneBookVault__InsufficientCollateral
            .selector
        );
        vault.openStaged(_plan(), _resolutionTimes());
    }

    // Enough collateral -> reserve $40 + buffer, buy ONLY the first stage (§6.7).
    function test_open_reservesFirstStage_andBuysIt() public {
        vm.prank(alice);
        vault.deposit(100_000_000);
        vm.prank(alice);
        uint bookId = vault.openStaged(_plan(), _resolutionTimes());

        assertEq(vault.bookReserved(bookId), 41_200_000); // $40 * 1.03 (§6.5 buffer, see _plan())
        assertEq(vault.bookStage(bookId), 0);
        assertTrue(vault.bookStatus(bookId) == VM_IOneBookVault.Status.ACTIVE);
        assertEq(vault.reserved(alice), 41_200_000);
        assertEq(vault.available(alice), 58_800_000);

        assertEq(adapter.calls(), 1); // only stage A acquired, not B
        assertEq(adapter.lastOutcome(), 0);
        assertEq(adapter.lastSize(), 100);
        assertTrue(adapter.lastSide() == RiskEngine.Side.LONG);
    }

    // Win stage A -> release A's $41.2 reserve, advance to B, reserve B's $25.5, buy B (§6.7 recycle).
    function test_resolve_winFirst_recyclesIntoNext() public {
        vm.prank(alice);
        vault.deposit(100_000_000);
        vm.prank(alice);
        uint bookId = vault.openStaged(_plan(), _resolutionTimes());

        vault.resolve(bookId, true);

        assertEq(vault.bookStage(bookId), 1);
        assertEq(vault.bookReserved(bookId), 25_500_000); // B = LONG 100 @0.25, $25 * 1.02 (§6.5)
        assertTrue(vault.bookStatus(bookId) == VM_IOneBookVault.Status.ACTIVE);
        // A's $60 profit is realized into balance, then B reserves $25.5 out of the grown balance.
        assertEq(vault.balance(alice), 160_000_000); // 100 + 60 profit
        assertEq(vault.reserved(alice), 25_500_000);
        assertEq(vault.available(alice), 134_500_000);

        assertEq(adapter.calls(), 2); // B now acquired
        assertEq(adapter.lastOutcome(), 1);
    }

    // Win A then win B (final) -> COMPLETE, both profits realized.
    function test_resolve_winBoth_completes() public {
        vm.prank(alice);
        vault.deposit(100_000_000);
        vm.prank(alice);
        uint bookId = vault.openStaged(_plan(), _resolutionTimes());

        vault.resolve(bookId, true); // win A: +$60
        vault.resolve(bookId, true); // win B: +$75

        assertTrue(vault.bookStatus(bookId) == VM_IOneBookVault.Status.COMPLETE);
        assertEq(vault.bookReserved(bookId), 0);
        assertEq(vault.reserved(alice), 0);
        assertEq(vault.balance(alice), 235_000_000); // 100 + 60 + 75
        assertEq(vault.available(alice), 235_000_000);
    }

    // Lose stage A -> ABORT, B never bought, and the $40 stake is actually lost (§6.7 "call it off").
    function test_resolve_loseFirst_aborts() public {
        vm.prank(alice);
        vault.deposit(100_000_000);
        vm.prank(alice);
        uint bookId = vault.openStaged(_plan(), _resolutionTimes());

        vault.resolve(bookId, false); // lose A: -$40

        assertTrue(vault.bookStatus(bookId) == VM_IOneBookVault.Status.ABORTED);
        assertEq(vault.bookReserved(bookId), 0);
        assertEq(vault.reserved(alice), 0);
        assertEq(vault.balance(alice), 60_000_000); // 100 - 40 stake lost
        assertEq(vault.available(alice), 60_000_000);
        assertEq(adapter.calls(), 1); // B never acquired
    }

    // A resolved book cannot be resolved again.
    function test_resolve_revertsWhenNotActive() public {
        vm.prank(alice);
        vault.deposit(100_000_000);
        vm.prank(alice);
        uint bookId = vault.openStaged(_plan(), _resolutionTimes());

        vault.resolve(bookId, false); // -> ABORTED
        vm.expectRevert(
            VM_IOneBookVault.Module__OneBookVault__BookNotActive.selector
        );
        vault.resolve(bookId, true);
    }

    // Only an address holding RESOLVER_ROLE can resolve a book.
    function test_resolve_revertsForNonResolver() public {
        vm.prank(alice);
        vault.deposit(100_000_000);
        vm.prank(alice);
        uint bookId = vault.openStaged(_plan(), _resolutionTimes());

        vm.prank(alice); // alice never granted RESOLVER_ROLE
        vm.expectRevert();
        vault.resolve(bookId, true);
    }
}
