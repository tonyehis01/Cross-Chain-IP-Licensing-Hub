import { describe, it, expect, beforeEach } from 'vitest';

// Mock Clarity contract functions for testing
class MockContract {
  constructor() {
    this.state = {
      nextIpId: 1,
      nextLicenseId: 1,
      platformFeeRate: 250,
      currentBlockCounter: 0,
      contractStartTime: 1640995200,
      isInitialized: false,
      ipRegistry: new Map(),
      licenseTerms: new Map(),
      activeLicenses: new Map(),
      crossChainBridges: new Map(),
      royaltyPayments: new Map(),
      ownerIps: new Map(),
      blockTimestamps: new Map()
    };
  }

  initialize() {
    if (this.state.isInitialized) {
      return { ok: true };
    }
    this.state.isInitialized = true;
    this.state.blockTimestamps.set(0, this.state.contractStartTime);
    return { ok: true };
  }

  advanceBlock() {
    this.state.currentBlockCounter++;
    const timestamp = this.state.contractStartTime + (this.state.currentBlockCounter * 600);
    this.state.blockTimestamps.set(this.state.currentBlockCounter, timestamp);
    return { ok: this.state.currentBlockCounter };
  }

  registerIp(title, description, ipType, metadataHash, crossChainEnabled, supportedChains) {
    const ipId = this.state.nextIpId;
    this.advanceBlock();
    
    const ipData = {
      owner: 'test-user',
      title,
      description,
      ipType,
      metadataHash,
      registrationTimestamp: this.state.blockTimestamps.get(this.state.currentBlockCounter),
      registrationBlock: this.state.currentBlockCounter,
      isActive: true,
      crossChainEnabled,
      supportedChains
    };

    this.state.ipRegistry.set(ipId, ipData);
    this.state.nextIpId++;
    
    return { ok: ipId };
  }

  setLicenseTerms(ipId, licenseType, pricePerUse, royaltyRate, maxDurationDays, transferable, commercialUse, attributionRequired) {
    const ipData = this.state.ipRegistry.get(ipId);
    if (!ipData) {
      return { err: 101 }; // ERR_NOT_FOUND
    }

    const maxDurationBlocks = maxDurationDays * 144; // BLOCKS_PER_DAY
    
    this.state.licenseTerms.set(ipId, {
      licenseType,
      pricePerUse,
      royaltyRate,
      maxDurationBlocks,
      transferable,
      commercialUse,
      attributionRequired
    });

    return { ok: true };
  }

  purchaseLicense(ipId, durationDays, maxUsage, targetChainId) {
    const ipData = this.state.ipRegistry.get(ipId);
    const terms = this.state.licenseTerms.get(ipId);
    
    if (!ipData || !terms) {
      return { err: 101 }; // ERR_NOT_FOUND
    }

    if (!ipData.isActive) {
      return { err: 103 }; // ERR_INVALID_LICENSE
    }

    // Check chain support if cross-chain enabled
    if (ipData.crossChainEnabled && !ipData.supportedChains.includes(targetChainId)) {
      return { err: 106 }; // ERR_INVALID_CHAIN
    }

    const licenseId = this.state.nextLicenseId;
    this.advanceBlock();

    const durationBlocks = durationDays * 144;
    const endBlock = this.state.currentBlockCounter + durationBlocks;
    const paymentAmount = terms.pricePerUse * maxUsage;

    this.state.activeLicenses.set(licenseId, {
      ipId,
      licensee: 'test-user',
      licenseType: terms.licenseType,
      startBlock: this.state.currentBlockCounter,
      endBlock,
      startTimestamp: this.state.blockTimestamps.get(this.state.currentBlockCounter),
      endTimestamp: this.state.blockTimestamps.get(this.state.currentBlockCounter) + (durationDays * 86400),
      paymentAmount,
      targetChain: targetChainId,
      isActive: true,
      usageCount: 0,
      maxUsage
    });

    this.state.nextLicenseId++;
    return { ok: licenseId };
  }

  useLicense(licenseId) {
    const license = this.state.activeLicenses.get(licenseId);
    if (!license) {
      return { err: 101 }; // ERR_NOT_FOUND
    }

    this.advanceBlock();

    if (!license.isActive || this.state.currentBlockCounter > license.endBlock) {
      return { err: 104 }; // ERR_EXPIRED_LICENSE
    }

    if (license.usageCount >= license.maxUsage) {
      return { err: 103 }; // ERR_INVALID_LICENSE
    }

    license.usageCount++;
    return { ok: true };
  }

  registerBridge(targetChainId, bridgeContract, feeRate, supportedOperations) {
    this.state.crossChainBridges.set(targetChainId, {
      bridgeContract,
      isActive: true,
      feeRate,
      supportedOperations
    });
    return { ok: true };
  }

  getIpInfo(ipId) {
    return this.state.ipRegistry.get(ipId) || null;
  }

  getLicenseInfo(licenseId) {
    return this.state.activeLicenses.get(licenseId) || null;
  }

  getCurrentInfo() {
    return {
      currentBlock: this.state.currentBlockCounter,
      estimatedTimestamp: this.state.contractStartTime + (this.state.currentBlockCounter * 600),
      contractStartTime: this.state.contractStartTime,
      isInitialized: this.state.isInitialized
    };
  }

  isLicenseValid(licenseId) {
    const license = this.state.activeLicenses.get(licenseId);
    if (!license) return false;
    
    return license.isActive && 
           this.state.currentBlockCounter <= license.endBlock && 
           license.usageCount < license.maxUsage;
  }
}

describe('Cross-Chain IP Licensing Hub Contract', () => {
  let contract;

  beforeEach(() => {
    contract = new MockContract();
  });

  describe('Contract Initialization', () => {
    it('should initialize contract successfully', () => {
      const result = contract.initialize();
      expect(result.ok).toBe(true);
      
      const info = contract.getCurrentInfo();
      expect(info.isInitialized).toBe(true);
      expect(info.currentBlock).toBe(0);
    });

    it('should advance blocks correctly', () => {
      contract.initialize();
      const result = contract.advanceBlock();
      
      expect(result.ok).toBe(1);
      expect(contract.getCurrentInfo().currentBlock).toBe(1);
    });
  });

  describe('IP Registration', () => {
    beforeEach(() => {
      contract.initialize();
    });

    it('should register IP successfully', () => {
      const result = contract.registerIp(
        'Test Patent',
        'A revolutionary test patent',
        'patent',
        new ArrayBuffer(32),
        true,
        ['ethereum', 'polygon']
      );

      expect(result.ok).toBe(1);
      
      const ipData = contract.getIpInfo(1);
      expect(ipData.title).toBe('Test Patent');
      expect(ipData.isActive).toBe(true);
      expect(ipData.crossChainEnabled).toBe(true);
      expect(ipData.supportedChains).toEqual(['ethereum', 'polygon']);
    });

    it('should set license terms correctly', () => {
      // Register IP first
      contract.registerIp('Test IP', 'Description', 'patent', new ArrayBuffer(32), false, []);
      
      const result = contract.setLicenseTerms(
        1, 'non-exclusive', 100, 500, 30, true, true, true
      );

      expect(result.ok).toBe(true);
    });
  });

  describe('License Management', () => {
    beforeEach(() => {
      contract.initialize();
      // Register IP and set terms
      contract.registerIp('Test IP', 'Description', 'patent', new ArrayBuffer(32), true, ['ethereum']);
      contract.setLicenseTerms(1, 'non-exclusive', 100, 500, 30, true, true, true);
    });

    it('should purchase license successfully', () => {
      const result = contract.purchaseLicense(1, 7, 5, 'ethereum');
      
      expect(result.ok).toBe(1);
      
      const licenseData = contract.getLicenseInfo(1);
      expect(licenseData.ipId).toBe(1);
      expect(licenseData.maxUsage).toBe(5);
      expect(licenseData.targetChain).toBe('ethereum');
      expect(licenseData.isActive).toBe(true);
    });

    it('should reject license purchase for unsupported chain', () => {
      const result = contract.purchaseLicense(1, 7, 5, 'unsupported-chain');
      
      expect(result.err).toBe(106); // ERR_INVALID_CHAIN
    });

    it('should use license successfully', () => {
      // Purchase license first
      contract.purchaseLicense(1, 7, 5, 'ethereum');
      
      const result = contract.useLicense(1);
      expect(result.ok).toBe(true);
      
      const licenseData = contract.getLicenseInfo(1);
      expect(licenseData.usageCount).toBe(1);
    });

    it('should validate license correctly', () => {
      // Purchase license first
      contract.purchaseLicense(1, 7, 5, 'ethereum');
      
      expect(contract.isLicenseValid(1)).toBe(true);
      expect(contract.isLicenseValid(999)).toBe(false); // Non-existent license
    });

    it('should prevent usage after max usage reached', () => {
      // Purchase license with max usage of 2
      contract.purchaseLicense(1, 7, 2, 'ethereum');
      
      // Use license twice
      contract.useLicense(1);
      contract.useLicense(1);
      
      // Third usage should fail
      const result = contract.useLicense(1);
      expect(result.err).toBe(103); // ERR_INVALID_LICENSE
    });
  });

  describe('Cross-Chain Bridge Management', () => {
    beforeEach(() => {
      contract.initialize();
    });

    it('should register bridge successfully', () => {
      const result = contract.registerBridge(
        'ethereum',
        'bridge-contract-address',
        100,
        ['transfer', 'mint']
      );

      expect(result.ok).toBe(true);
    });
  });

  describe('Edge Cases', () => {
    beforeEach(() => {
      contract.initialize();
    });

    it('should handle non-existent IP lookup', () => {
      const ipData = contract.getIpInfo(999);
      expect(ipData).toBeNull();
    });

    it('should handle non-existent license lookup', () => {
      const licenseData = contract.getLicenseInfo(999);
      expect(licenseData).toBeNull();
    });

    it('should prevent setting terms for non-existent IP', () => {
      const result = contract.setLicenseTerms(999, 'exclusive', 100, 500, 30, false, true, true);
      expect(result.err).toBe(101); // ERR_NOT_FOUND
    });

    it('should prevent purchasing license for non-existent IP', () => {
      const result = contract.purchaseLicense(999, 7, 5, 'ethereum');
      expect(result.err).toBe(101); // ERR_NOT_FOUND
    });
  });
});