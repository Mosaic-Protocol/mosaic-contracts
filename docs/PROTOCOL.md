# Mosaic Protocol — Technical Documentation

This document describes the Mosaic smart contract architecture from a developer’s perspective: core concepts, data flow, and how to create modules and workflows.

---

## 1. Architecture Overview

The protocol is organized around **singletons** (one instance per network) and **per-workflow state** (each workflow is a coordinator plus its modules).

| Component | Role |
|-----------|------|
| **CP_ProtocolAdmin** | Governor: owns beacons, sets fee manager and module factory, timelock for upgrades. |
| **CP_ModuleFactory** | Registers module metadata → beacon; deploys module proxies for a given coordinator. |
| **CP_CoordinatorFactory** | Deploys workflow coordinators and wires them with funding manager, authorizer, payment processor, and optional modules. |
| **CP_FeeRegistry** | Protocol fee configuration per workflow/module/selector; treasury address. |
| **CP_TransactionRelay** | Trusted forwarder for meta-transactions and multicall. |
| **CP_WorkflowCoordinator** | Per-workflow “coordinator”: holds funding manager, authorizer, payment processor, and a list of logic modules. |

**Benefits for integrators:** Single factory entry point for workflows; modules are reusable and upgradeable via beacons; protocol fees are centralized and configurable.

---

## 2. Core Concepts

### 2.1 Workflow (Coordinator)

A **workflow** is one `CP_WorkflowCoordinator` instance. It has:

- **Funding manager** (`VM_IVaultManager`): holds and transfers the workflow’s collateral token; defines `token()` and `transferOrchestratorToken(to, amount)`.
- **Authorizer** (`AG_IAuthorizer`): access control for the workflow; used by modules via `onlyOrchestratorAdmin`, `onlyModuleRole`, etc.
- **Payment processor** (`PR_IPaymentProcessor`): executes and tracks payments initiated by modules that implement `B_IPaymentClient`.
- **Logic modules**: any additional modules (e.g. launchpad, staking, bounty) that implement `CP_IModule` and are registered on the coordinator.

The collateral token is fixed at workflow creation (it comes from the funding manager). Authorizer, funding manager, and payment processor can be swapped only through a **timelock** (initiate → wait → execute) to reduce governance risk.

### 2.2 Module

A **module** is any contract that:

1. Implements `CP_IModule` (including `init(orchestrator, metadata, configData)` and metadata/identifier getters).
2. Is deployed through `CP_ModuleFactory` (so it is tied to a coordinator and a beacon).
3. Is either one of the three privileged types (authorizer, funding manager, payment processor) or a **logic module** listed in the coordinator.

Modules receive their **coordinator** at `init` and use it to:

- Enforce access: `onlyOrchestratorAdmin`, `onlyModuleRole(role)`, `onlyPaymentClient`, `onlyOrchestrator`.
- Access shared components: `orchestrator().fundingManager()`, `orchestrator().authorizer()`, `orchestrator().paymentProcessor()`, `orchestrator().governor()`.
- Optional: protocol fees via `_getFeeManagerCollateralFeeData` / `_getFeeManagerIssuanceFeeData` (BPS and treasury from `CP_FeeRegistry`).

Module **metadata** (`CP_IModule.Metadata`) is `(majorVersion, minorVersion, patchVersion, url, title)`. The **identifier** is `keccak256(abi.encode(majorVersion, url, title))` and is used by the module factory to resolve the beacon. This gives stable, versioned module types and allows upgrades by changing the beacon implementation.

### 2.3 Beacon and Upgradeability

Each module type is backed by a **beacon** (implementation pointer). The factory stores `metadata identifier → beacon`. Proxies are either:

- **Beacon proxies**: delegate to the beacon’s implementation (protocol-wide upgrades when the governor updates the beacon).
- **Transparent upgradeable proxies**: when `WorkflowConfig.independentUpdates` is true, the workflow (or a specific module) can be upgraded by an `independentUpdateAdmin` without going through protocol governance.

So: default path is protocol-controlled upgrades; optional path is per-workflow or per-module upgrade control.

---

## 3. Workflow Coordinator in Detail

### 3.1 Initialization

`CP_WorkflowCoordinator.init` is called by `CP_CoordinatorFactory` with:

- `orchestratorId`: unique id from the factory counter.
- `moduleFactory`: used to validate that added modules belong to this coordinator.
- `modules`: initial list of logic modules (excluding the three privileged ones).
- `fundingManager`, `authorizer`, `paymentProcessor`, `governor`: the three required components and the protocol governor.

The three privileged modules are added internally; the factory then passes the same coordinator and configs so the factory can create and init all modules (including optional ones) before the coordinator’s `init` runs. After that, optional modules are initialized in a second step (`_initModules`).

### 3.2 Module List and Timelock

- **Add/remove logic modules** only (not authorizer, funding manager, or payment processor).
- **Max modules** is 128 (including the three privileged), to avoid gas issues.
- Changes go through a **72-hour timelock**: `initiateAddModuleWithTimelock` / `initiateRemoveModuleWithTimelock`, then after the delay `executeAddModule` / `executeRemoveModule`. Cancellation is possible before execute.

Only addresses that have the **admin role** on the authorizer can initiate/execute/cancel (i.e. workflow admins).

### 3.3 Module Validation

When adding a module, the coordinator checks:

- Contract implements `CP_IModule`.
- It is not one of the three privileged interfaces (authorizer, vault manager, payment processor); those are set only at creation or via their dedicated timelock flows.
- The module factory reports that this proxy’s coordinator is this coordinator (`getOrchestratorOfProxy(module) == address(this)`).

So every module must have been created by the factory for this specific workflow.

---

## 4. Module Factory in Detail

### 4.1 Registration

Only the **governor** (ProtocolAdmin) can register metadata: `registerMetadata(metadata, beacon)`. Once registered, the beacon for that identifier cannot be changed (prevents breaking existing proxies). Valid metadata requires non-empty `url` and `title`, and version not `0.0.0`.

### 4.2 Creating Modules

- **createModuleProxy(metadata, coordinator, workflowConfig)**  
  Deploys a proxy (BeaconProxy or TransparentUpgradeableProxy depending on `workflowConfig.independentUpdates`), records `proxy → coordinator` in the factory, does **not** call `init`.

- **createAndInitModule(metadata, coordinator, configData, workflowConfig)**  
  Calls `createModuleProxy` then `CP_IModule(proxy).init(coordinator, metadata, configData)`.

So the factory always creates proxies and optionally inits them. The coordinator factory uses `createAndInitModule` for the three privileged modules and for optional modules it first creates proxies, inits the coordinator, then inits the optional modules so they can safely use the coordinator in their `init`.

### 4.3 Salt and Determinism

Proxy creation uses a salt `keccak256(abi.encodePacked(_msgSender(), nonce))` with a per-sender nonce. So the same sender gets deterministic addresses across chains if they use the same nonce; different senders or different nonces get different proxies.

---

## 5. How to Create a Module

### 5.1 Contract Requirements

1. **Inherit `CP_Module`** (and any specific interfaces, e.g. `AG_IAuthorizer`, `VM_IVaultManager`, `PR_IPaymentProcessor`, or your custom logic interface).

2. **Implement `init`**:
   - Decode `configData` as needed.
   - Call `__Module_init(orchestrator_, metadata)` (and your own state init).
   - Revert if config is invalid (e.g. zero addresses).

3. **Implement interface and metadata**:
   - Override `supportsInterface` to include your module’s interface id.
   - Use the same `Metadata` that will be registered in the factory (same `majorVersion`, `url`, `title`).

4. **Use the right modifiers** for access:
   - `onlyOrchestratorAdmin`: workflow admin only.
   - `onlyModuleRole(role)` / `onlyModuleRoleAdmin(role)`: role held (or admin of role) in the authorizer for this module.
   - `onlyOrchestrator`: only the workflow coordinator (for callbacks from the coordinator).
   - `onlyPaymentClient`: only modules that are registered and implement `B_IPaymentClient`.

5. **Optional**: Implement `B_IDependencyReceiver` if the module needs references to other modules (e.g. a workflow factory that needs a “coordinator builder” module). The deployer must call `supplyDependencies(dependencies)` after deployment so the module can resolve other modules by interface from the same coordinator.

### 5.2 Deployment and Registration (Protocol Side)

1. Deploy the **implementation** (or use an existing one).
2. Deploy a **beacon** pointing to that implementation; the beacon owner should be the governor (ProtocolAdmin).
3. Call **ModuleFactory.registerMetadata(metadata, beacon)** from the governor (or have it done at protocol init).

After that, any workflow can use this module type by passing the same `metadata` and appropriate `configData` when creating the workflow.

### 5.3 Usage in a Workflow

- **New workflow**: When building a workflow via `CP_CoordinatorFactory.createOrchestrator`, include a `ModuleConfig` in `moduleConfigs` with your `metadata` and `configData`. The factory will create and init the module and register it on the coordinator.
- **Existing workflow**: Use `initiateAddModuleWithTimelock(module)` (where `module` is an already-created proxy for this coordinator). After the timelock, call `executeAddModule(module)`. Creating a proxy for an existing coordinator is done by calling the module factory’s `createAndInitModule` with that coordinator (usually by an admin or a factory module that has the right permissions).

**Benefits:** Single implementation, many proxies; upgrades via beacon; protocol can enforce fees and governance; modules are isolated per workflow (coordinator + authorizer scope).

---

## 6. How to Create a Workflow

### 6.1 Via Coordinator Factory (Low-Level)

Call **CP_CoordinatorFactory.createOrchestrator**:

```solidity
createOrchestrator(
    workflowConfig,           // independentUpdates, independentUpdateAdmin
    fundingManagerConfig,      // metadata + configData for VM_IVaultManager
    authorizerConfig,          // metadata + configData for AG_IAuthorizer
    paymentProcessorConfig,    // metadata + configData for PR_IPaymentProcessor
    moduleConfigs             // array of ModuleConfig for logic modules
)
```

- **WorkflowConfig**: Set `independentUpdates` and `independentUpdateAdmin` if this workflow (and optionally its modules) should use transparent proxies and an independent upgrade admin.
- **ModuleConfig** = `(metadata, configData)` for each module. The three required modules must implement the three privileged interfaces; the factory will create and init them and the coordinator, then init the optional modules.

The factory assigns the next `orchestratorId`, deploys the coordinator proxy, deploys all modules via the module factory, inits the coordinator with the three privileged modules and the list of optional module addresses, then inits each optional module. You get back the `CP_IWorkflowCoordinator` instance.

**Typical usage:** Scripts or deployer UIs that compose workflows from known module types and configs.

### 6.2 Via a Workflow Factory Module (High-Level)

Many workflows are created through a **workflow factory** module already attached to an existing coordinator. Example: **WF_Launchpad**.

1. The deployer has a coordinator that includes a module implementing `WF_ILaunchpad` (e.g. `WF_Launchpad`) and a module implementing `PR_ILaunchpadCoordinatorBuilder` (e.g. `PR_LaunchpadCoordinatorBuilder`).
2. The Launchpad module gets the builder via dependency injection (`supplyDependencies`) so it knows the builder’s address.
3. The user calls something like **createWorkflow(threshold, vaultAllocationBps, strategyExecutorAddress, bondingCurveParams, issuanceTokenParams)** on the Launchpad module.
4. The Launchpad module:
   - Deploys or obtains an issuance token.
   - Calls **PR_LaunchpadCoordinatorBuilder.createOrchestrator(...)** with creator, threshold, curve params, supply, vault allocation, token address, strategy executor, and the **coordinator factory** address.
   - The builder uses `CP_CoordinatorFactory` to create a new coordinator with the right funding manager, authorizer, payment processor, and optional modules (e.g. quadratic launchpad vault, multi-asset vault), all with the right config.
   - The Launchpad module then wires the new coordinator (e.g. sets minter, sets vault on the funding manager, emits event).

So “creating a workflow” from the product perspective is often: call a workflow factory module on an existing parent coordinator; that module uses the coordinator factory and builder modules under the hood.

**Benefits:** One transaction for the user; workflow shape and defaults are encoded in the factory module; fees and governance stay in the protocol; many workflows can be spun up from the same parent.

---

## 7. Key Interfaces (Summary)

| Interface | Purpose |
|-----------|---------|
| **CP_IModule** | init, metadata, identifier, coordinator, role grant/revoke from module. |
| **CP_IWorkflowCoordinator** | orchestratorId, fundingManager, authorizer, paymentProcessor, governor; add/remove modules (with timelock); set authorizer/fundingManager/paymentProcessor (with timelock). |
| **VM_IVaultManager** | token(), transferOrchestratorToken(to, amount). Funding manager holds the workflow collateral. |
| **AG_IAuthorizer** | checkForRole, generateRoleId; grant/revoke from module; global roles; getAdminRole. |
| **PR_IPaymentProcessor** | processPayments(client), cancelRunningPayments(client); unclaimable and claimPreviouslyUnclaimable. |
| **B_IPaymentClient** | Implemented by modules that create payment orders processed by the workflow’s payment processor. |

---

## 8. Fees and Governance

- **CP_FeeRegistry** is set by the governor and holds max fee (BPS), treasury, and per-workflow/per-module/per-selector fee configuration.
- Modules that charge protocol fees call `_getFeeManagerCollateralFeeData(selector)` or `_getFeeManagerIssuanceFeeData(selector)` to get (feeBps, treasury) and then transfer the fee to the treasury.
- **CP_ProtocolAdmin** owns the module factory (and related beacons), sets fee manager and module factory, and can register new module types (metadata + beacon). Upgrades of shared modules are done by updating the beacon implementation (only governor).

---

## 9. Dependency Injection (Optional Modules)

Some modules need references to other modules on the same coordinator (e.g. a workflow factory needs a coordinator builder). They implement **B_IDependencyReceiver**:

- **getDependencyInterfaceIds()**: returns the list of interface ids they need (e.g. `PR_ILaunchpadCoordinatorBuilder`).
- **supplyDependencies(dependencies)**: called once with addresses in the same order; the module stores them (e.g. `bcOrchestratorBuilder = dependencies_[readIndex]`).

The **deployer** (script or parent workflow) must resolve these addresses (e.g. by scanning `orchestrator.listModules()` and matching interfaces) and call `supplyDependencies` after deployment. The deployment script in this repo does that for known workflow factory modules.

---

## 10. Security and Conventions

- **Module storage**: Use the `__Module_` prefix for module state; only the coordinator should call functions that mutate that state and only when documented (`onlyOrchestrator`).
- **Reentrancy**: Follow the usual checks-effects-interactions pattern; the protocol does not use a global reentrancy guard.
- **Timelock**: Privileged component and module list changes are timelocked (72 hours) so users can react to malicious or risky updates.
- **Proxies**: All modules and coordinators are proxy-based; avoid constructor logic and use `initializer` and storage gaps for upgradeability.

For audits, bug bounties, and reporting, see the repository’s [SECURITY.md](../SECURITY.md) and the contacts listed there.
