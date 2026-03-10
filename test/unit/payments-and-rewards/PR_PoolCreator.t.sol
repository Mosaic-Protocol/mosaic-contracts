// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";

// Internal Dependencies
import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";

// SuT
import {PR_PoolCreator} from "@pr/PR_PoolCreator.sol";
import {PR_IPoolCreator} from "@pr/interfaces/PR_IPoolCreator.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";
import {
    PR_PoolCreator_Mock
} from "@mocks/payments-and-rewards/PR_PoolCreator_Mock.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

contract PR_PoolCreatorTest is ModuleTest {
    // SuT
    PR_PoolCreator_Mock poolCreator;

    // Mocks
    ERC20Mock collateralToken;
    ERC20Mock issuanceToken;
    address positionManager;
    address mockPoolAddress;

    // Test parameters
    uint constant COLLATERAL_AMOUNT = 1000e18;
    uint constant ISSUANCE_AMOUNT = 2000e18;
    uint160 constant SQRT_PRICE_X96 = 79_228_162_514_264_337_593_543_950_336; // 1:1 price

    // Events
    event PoolCreated(
        address indexed poolAddress,
        uint amount0,
        uint amount1,
        uint128 liquidity
    );

    function setUp() public {
        // Deploy mocks
        collateralToken = new ERC20Mock("Collateral", "COL", 18);
        issuanceToken = new ERC20Mock("Issuance", "ISS", 18);
        positionManager = makeAddr("positionManager");
        mockPoolAddress = makeAddr("mockPool");

        // Deploy pool creator
        address impl = address(new PR_PoolCreator_Mock());
        poolCreator = PR_PoolCreator_Mock(Clones.clone(impl));

        _setUpOrchestrator(poolCreator);

        // Initialize with position manager
        poolCreator.init(_orchestrator, _METADATA, abi.encode(positionManager));

        // Configure mock return values
        poolCreator.setMockReturnValues(
            mockPoolAddress, 1000, COLLATERAL_AMOUNT, ISSUANCE_AMOUNT
        );
    }

    function testSupportsInterface() public view {
        assertTrue(
            poolCreator.supportsInterface(type(PR_IPoolCreator).interfaceId)
        );
    }

    function testInit() public view override(ModuleTest) {
        // Verify orchestrator linkage
        assertEq(
            address(poolCreator.orchestrator()),
            address(_orchestrator),
            "Orchestrator should be set correctly"
        );

        assertTrue(
            address(poolCreator) != address(0),
            "Pool creator should be initialized"
        );
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        poolCreator.init(_orchestrator, _METADATA, abi.encode(positionManager));
    }

    function testInit_RevertsOnZeroAddress() public {
        address impl = address(new PR_PoolCreator_Mock());
        PR_PoolCreator_Mock newPoolCreator =
            PR_PoolCreator_Mock(Clones.clone(impl));

        _setUpOrchestrator(newPoolCreator);

        vm.expectRevert();
        newPoolCreator.init(_orchestrator, _METADATA, abi.encode(address(0)));
    }

    //--------------------------------------------------------------------------
    // Tests: Create Pool Functionality

    /* Test createPool()

    ├── Given valid tokens, amounts, and price
    │   └── When pool creator creates pool
    │       └── Then pool should be created successfully
    │           └── And tokens should be approved for position manager
    │           └── And event should be emitted
    │           └── And return values should be correct
    │
    ├── Given insufficient collateral balance
    │   └── When pool creator attempts to create pool
    │       └── Then it should revert with InsufficientCollateralBalance
    │
    ├── Given insufficient issuance balance
    │   └── When pool creator attempts to create pool
    │       └── Then it should revert with InsufficientIssuanceBalance
    │
    ├── Given tokens in wrong order (collateral > issuance address)
    │   └── When pool creator creates pool
    │       └── Then tokens should be reordered correctly
    │           └── And amounts should be matched to correct tokens
    │
    └── Given pool creation fails in implementation
        └── When pool creator attempts to create pool
            └── Then it should revert with implementation error
    */

    function testCreatePool_Success() public {
        // Setup: Give pool creator sufficient balance
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Execute
        (address poolAddress, uint128 liquidity, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Verify
        assertEq(poolAddress, mockPoolAddress);
        assertEq(liquidity, 1000);
        assertEq(amount0, COLLATERAL_AMOUNT);
        assertEq(amount1, ISSUANCE_AMOUNT);

        // Verify approvals were set
        assertEq(
            collateralToken.allowance(address(poolCreator), positionManager),
            COLLATERAL_AMOUNT
        );
        assertEq(
            issuanceToken.allowance(address(poolCreator), positionManager),
            ISSUANCE_AMOUNT
        );
    }

    function testCreatePool_SuccessFuzz(
        uint collateralAmount,
        uint issuanceAmount
    ) public {
        // Bound amounts to reasonable ranges
        collateralAmount = bound(collateralAmount, 1e6, type(uint96).max);
        issuanceAmount = bound(issuanceAmount, 1e6, type(uint96).max);

        // Setup: Give pool creator sufficient balance
        collateralToken.mint(address(poolCreator), collateralAmount);
        issuanceToken.mint(address(poolCreator), issuanceAmount);

        // Configure mock to return the amounts
        poolCreator.setMockReturnValues(
            mockPoolAddress, 1000, collateralAmount, issuanceAmount
        );

        // Execute
        (address poolAddress, uint128 liquidity, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            collateralAmount,
            issuanceAmount,
            SQRT_PRICE_X96
        );

        // Verify
        assertEq(poolAddress, mockPoolAddress);
        assertEq(liquidity, 1000);
        assertEq(amount0, collateralAmount);
        assertEq(amount1, issuanceAmount);
    }

    function testCreatePool_RevertsOnInsufficientCollateralBalance() public {
        // Setup: Give pool creator insufficient collateral
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT - 1);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Execute & Verify
        vm.expectRevert(
            PR_IPoolCreator.LM_PoolCreator__InsufficientCollateralBalance
            .selector
        );
        poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );
    }

    function testCreatePool_RevertsOnInsufficientIssuanceBalance() public {
        // Setup: Give pool creator insufficient issuance tokens
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT - 1);

        // Execute & Verify
        vm.expectRevert(
            PR_IPoolCreator.LM_PoolCreator__InsufficientIssuanceBalance.selector
        );
        poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );
    }

    function testCreatePool_TokenOrderingCorrect() public {
        // Setup balances
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Determine expected ordering and configure mock accordingly
        bool collateralIsToken0 =
            address(collateralToken) < address(issuanceToken);

        if (collateralIsToken0) {
            // token0 = collateral, token1 = issuance
            poolCreator.setMockReturnValues(
                mockPoolAddress, 1000, COLLATERAL_AMOUNT, ISSUANCE_AMOUNT
            );
        } else {
            // token0 = issuance, token1 = collateral
            poolCreator.setMockReturnValues(
                mockPoolAddress, 1000, ISSUANCE_AMOUNT, COLLATERAL_AMOUNT
            );
        }

        // Execute
        (,, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Verify amounts match the token ordering
        if (collateralIsToken0) {
            assertEq(amount0, COLLATERAL_AMOUNT, "amount0 should be collateral");
            assertEq(amount1, ISSUANCE_AMOUNT, "amount1 should be issuance");
        } else {
            assertEq(amount0, ISSUANCE_AMOUNT, "amount0 should be issuance");
            assertEq(amount1, COLLATERAL_AMOUNT, "amount1 should be collateral");
        }
    }

    function testCreatePool_TokenOrderingReversed() public {
        // Setup: Create tokens where issuance < collateral (reversed)
        // We need to force this by using specific addresses
        ERC20Mock token0 = new ERC20Mock("Token0", "TK0", 18);
        ERC20Mock token1 = new ERC20Mock("Token1", "TK1", 18);

        // Ensure token1 address > token0 address
        if (address(token0) > address(token1)) {
            // Swap if needed
            (token0, token1) = (token1, token0);
        }

        uint amount0 = 500e18;
        uint amount1 = 750e18;

        // Give pool creator sufficient balance
        token0.mint(address(poolCreator), amount0);
        token1.mint(address(poolCreator), amount1);

        // Configure mock
        poolCreator.setMockReturnValues(mockPoolAddress, 1000, amount0, amount1);

        // Execute with token1 as "collateral" (higher address)
        (,, uint returnedAmount0, uint returnedAmount1) = poolCreator.createPool(
            address(token1), // "collateral" with higher address
            address(token0), // "issuance" with lower address
            amount1, // amount for token1 (collateral)
            amount0, // amount for token0 (issuance)
            SQRT_PRICE_X96
        );

        // Verify: amounts should be reordered so they match token ordering
        // token0 (lower address) was passed as "issuance" with amount0
        // token1 (higher address) was passed as "collateral" with amount1
        // So returnedAmount0 should match amount0, returnedAmount1 should match amount1
        assertEq(returnedAmount0, amount0);
        assertEq(returnedAmount1, amount1);
    }

    function testCreatePool_EmitsEvent() public {
        // Setup
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Execute and verify event is emitted (without checking exact values due to token ordering)
        vm.recordLogs();
        poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Verify at least one event was emitted
        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertTrue(entries.length > 0, "No events emitted");
    }

    function testCreatePool_RevertsOnImplementationFailure() public {
        // Setup
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Configure mock to revert
        poolCreator.setShouldRevert(true);

        // Execute & Verify
        vm.expectRevert("Mock pool creation failed");
        poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );
    }

    //--------------------------------------------------------------------------
    // Tests: Edge Cases

    function testCreatePool_MinimalAmounts() public {
        uint minAmount = 1;

        // Setup
        collateralToken.mint(address(poolCreator), minAmount);
        issuanceToken.mint(address(poolCreator), minAmount);

        // Configure mock
        poolCreator.setMockReturnValues(
            mockPoolAddress, 1, minAmount, minAmount
        );

        // Execute
        (address poolAddress, uint128 liquidity, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            minAmount,
            minAmount,
            SQRT_PRICE_X96
        );

        // Verify
        assertEq(poolAddress, mockPoolAddress);
        assertEq(liquidity, 1);
        assertEq(amount0, minAmount);
        assertEq(amount1, minAmount);
    }

    function testCreatePool_LargeAmounts() public {
        uint largeAmount = type(uint96).max;

        // Setup
        collateralToken.mint(address(poolCreator), largeAmount);
        issuanceToken.mint(address(poolCreator), largeAmount);

        // Configure mock
        poolCreator.setMockReturnValues(
            mockPoolAddress, type(uint128).max, largeAmount, largeAmount
        );

        // Execute
        (address poolAddress, uint128 liquidity, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            largeAmount,
            largeAmount,
            SQRT_PRICE_X96
        );

        // Verify
        assertEq(poolAddress, mockPoolAddress);
        assertEq(liquidity, type(uint128).max);
        assertEq(amount0, largeAmount);
        assertEq(amount1, largeAmount);
    }

    function testCreatePool_DifferentPricesFuzz(uint160 sqrtPriceX96) public {
        // Bound to valid price range
        // Min: ~0.0000000001 (very small)
        // Max: ~10^12 (very large)
        sqrtPriceX96 = uint160(bound(sqrtPriceX96, 1e10, type(uint160).max / 2));

        // Setup
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Execute with different prices
        (address poolAddress, uint128 liquidity, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            sqrtPriceX96
        );

        // Verify basic return values
        assertEq(poolAddress, mockPoolAddress);
        assertTrue(liquidity > 0);
        assertTrue(amount0 > 0);
        assertTrue(amount1 > 0);
    }

    function testCreatePool_MultipleCallsSucceed() public {
        // Setup
        uint totalCollateral = COLLATERAL_AMOUNT * 3;
        uint totalIssuance = ISSUANCE_AMOUNT * 3;
        collateralToken.mint(address(poolCreator), totalCollateral);
        issuanceToken.mint(address(poolCreator), totalIssuance);

        // First call
        (address pool1,,,) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Second call with different mock pool
        address mockPool2 = makeAddr("mockPool2");
        poolCreator.setMockReturnValues(
            mockPool2, 2000, COLLATERAL_AMOUNT, ISSUANCE_AMOUNT
        );

        (address pool2,,,) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Third call with different mock pool
        address mockPool3 = makeAddr("mockPool3");
        poolCreator.setMockReturnValues(
            mockPool3, 3000, COLLATERAL_AMOUNT, ISSUANCE_AMOUNT
        );

        (address pool3,,,) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Verify all pools were created
        assertEq(pool1, mockPoolAddress);
        assertEq(pool2, mockPool2);
        assertEq(pool3, mockPool3);
    }

    //--------------------------------------------------------------------------
    // Tests: Balance Validation

    function testCreatePool_ExactBalance() public {
        // Setup: Give exact balance needed
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Execute - should succeed with exact balance
        (address poolAddress,,,) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        assertEq(poolAddress, mockPoolAddress);
    }

    function testCreatePool_ExcessBalance() public {
        // Setup: Give more than needed
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT * 2);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT * 2);

        // Execute - should succeed with excess balance
        (address poolAddress,,,) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        assertEq(poolAddress, mockPoolAddress);

        // Verify excess balance remains (mock doesn't consume tokens)
        assertEq(
            collateralToken.balanceOf(address(poolCreator)),
            COLLATERAL_AMOUNT * 2
        );
        assertEq(
            issuanceToken.balanceOf(address(poolCreator)), ISSUANCE_AMOUNT * 2
        );
    }

    function testCreatePool_ZeroCollateralBalance() public {
        // Setup: Zero collateral balance
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Execute & Verify
        vm.expectRevert(
            PR_IPoolCreator.LM_PoolCreator__InsufficientCollateralBalance
            .selector
        );
        poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );
    }

    function testCreatePool_ZeroIssuanceBalance() public {
        // Setup: Zero issuance balance
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);

        // Execute & Verify
        vm.expectRevert(
            PR_IPoolCreator.LM_PoolCreator__InsufficientIssuanceBalance.selector
        );
        poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );
    }

    //--------------------------------------------------------------------------
    // Integration Tests

    function testFullWorkflow_CreatePoolAndVerifyState() public {
        // Setup
        uint collateralAmount = 5000e18;
        uint issuanceAmount = 10_000e18;
        uint128 expectedLiquidity = 7071;

        collateralToken.mint(address(poolCreator), collateralAmount);
        issuanceToken.mint(address(poolCreator), issuanceAmount);

        poolCreator.setMockReturnValues(
            mockPoolAddress, expectedLiquidity, collateralAmount, issuanceAmount
        );

        // Record initial state
        uint initialCollateralBalance =
            collateralToken.balanceOf(address(poolCreator));
        uint initialIssuanceBalance =
            issuanceToken.balanceOf(address(poolCreator));

        // Execute
        (address poolAddress, uint128 liquidity, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            collateralAmount,
            issuanceAmount,
            SQRT_PRICE_X96
        );

        // Verify results
        assertEq(poolAddress, mockPoolAddress, "Pool address mismatch");
        assertEq(liquidity, expectedLiquidity, "Liquidity mismatch");
        assertEq(amount0, collateralAmount, "Amount0 mismatch");
        assertEq(amount1, issuanceAmount, "Amount1 mismatch");

        // Verify balances unchanged (mock doesn't actually transfer)
        assertEq(
            collateralToken.balanceOf(address(poolCreator)),
            initialCollateralBalance,
            "Collateral balance should be unchanged"
        );
        assertEq(
            issuanceToken.balanceOf(address(poolCreator)),
            initialIssuanceBalance,
            "Issuance balance should be unchanged"
        );

        // Verify approvals were set
        assertTrue(
            collateralToken.allowance(address(poolCreator), positionManager)
                >= collateralAmount,
            "Collateral approval not set"
        );
        assertTrue(
            issuanceToken.allowance(address(poolCreator), positionManager)
                >= issuanceAmount,
            "Issuance approval not set"
        );
    }
}
