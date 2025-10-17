import { describe, it, expect, beforeEach } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const address1 = accounts.get("wallet_1")!;
const address2 = accounts.get("wallet_2")!;
const deployerAddress = accounts.get("deployer")!;

/*
  The test below is an example. Learn more in the clarinet-sdk readme:
  https://github.com/hirosystems/clarinet/blob/develop/components/clarinet-sdk/README.md
*/

describe("Audit System Contract", () => {
  beforeEach(() => {
    // Reset simnet state before each test
    simnet.setEpoch("3.0");
  });

  describe("Contract Initialization", () => {
    it("should initialize with deployer as authorized reviewer", () => {
      const result = simnet.callReadOnlyFn(
        "audit-system",
        "is-authorized-reviewer",
        [Cl.standardPrincipal(deployerAddress)],
        address1
      );
      expect(result.result).toBeBool(true);
    });

    it("should start with zero total audits", () => {
      const result = simnet.callReadOnlyFn(
        "audit-system",
        "get-total-audits",
        [],
        address1
      );
      expect(result.result).toBeUint(0);
    });

    it("should return correct contract owner", () => {
      const result = simnet.callReadOnlyFn(
        "audit-system",
        "get-contract-owner",
        [],
        address1
      );
      expect(result.result).toBePrincipal(deployerAddress);
    });
  });

  describe("Audit Record Creation", () => {
    it("should successfully create a new audit record", () => {
      const result = simnet.callPublicFn(
        "audit-system",
        "create-audit-record",
        [
          Cl.stringAscii("CAMPAIGN_001"),
          Cl.stringAscii("DONATION"),
          Cl.uint(1000),
          Cl.stringAscii("Initial donation from supporter")
        ],
        address1
      );
      expect(result.result).toBeOk(Cl.uint(1));
    });

    it("should increment audit counter after creation", () => {
      simnet.callPublicFn(
        "audit-system",
        "create-audit-record",
        [
          Cl.stringAscii("CAMPAIGN_001"),
          Cl.stringAscii("DONATION"),
          Cl.uint(1000),
          Cl.stringAscii("Test donation")
        ],
        address1
      );

      const result = simnet.callReadOnlyFn(
        "audit-system",
        "get-total-audits",
        [],
        address1
      );
      expect(result.result).toBeUint(1);
    });

    it("should reject audit with zero amount", () => {
      const result = simnet.callPublicFn(
        "audit-system",
        "create-audit-record",
        [
          Cl.stringAscii("CAMPAIGN_001"),
          Cl.stringAscii("DONATION"),
          Cl.uint(0),
          Cl.stringAscii("Invalid zero donation")
        ],
        address1
      );
      expect(result.result).toBeErr(Cl.uint(104)); // ERR_INVALID_AMOUNT
    });

    it("should reject audit with empty campaign ID", () => {
      const result = simnet.callPublicFn(
        "audit-system",
        "create-audit-record",
        [
          Cl.stringAscii(""),
          Cl.stringAscii("DONATION"),
          Cl.uint(1000),
          Cl.stringAscii("Test donation")
        ],
        address1
      );
      expect(result.result).toBeErr(Cl.uint(101)); // ERR_INVALID_AUDIT_ID
    });
  });

  describe("Audit Record Retrieval", () => {
    it("should retrieve created audit record", () => {
      // Create an audit first
      simnet.callPublicFn(
        "audit-system",
        "create-audit-record",
        [
          Cl.stringAscii("CAMPAIGN_001"),
          Cl.stringAscii("DONATION"),
          Cl.uint(1000),
          Cl.stringAscii("Test donation")
        ],
        address1
      );

      const result = simnet.callReadOnlyFn(
        "audit-system",
        "get-audit-record",
        [Cl.uint(1)],
        address1
      );

      expect(result.result).toBeSome();
      const auditRecord = result.result.value;
      expect(auditRecord["campaign-id"]).toBeAscii("CAMPAIGN_001");
      expect(auditRecord["amount"]).toBeUint(1000);
      expect(auditRecord["status"]).toBeUint(0); // PENDING
    });

    it("should return none for non-existent audit record", () => {
      const result = simnet.callReadOnlyFn(
        "audit-system",
        "get-audit-record",
        [Cl.uint(999)],
        address1
      );
      expect(result.result).toBeNone();
    });

    it("should check if audit exists", () => {
      // Create an audit first
      simnet.callPublicFn(
        "audit-system",
        "create-audit-record",
        [
          Cl.stringAscii("CAMPAIGN_001"),
          Cl.stringAscii("DONATION"),
          Cl.uint(1000),
          Cl.stringAscii("Test donation")
        ],
        address1
      );

      const existsResult = simnet.callReadOnlyFn(
        "audit-system",
        "audit-exists",
        [Cl.uint(1)],
        address1
      );
      expect(existsResult.result).toBeBool(true);

      const notExistsResult = simnet.callReadOnlyFn(
        "audit-system",
        "audit-exists",
        [Cl.uint(999)],
        address1
      );
      expect(notExistsResult.result).toBeBool(false);
    });
  });

  describe("Campaign Summary", () => {
    it("should update campaign summary after audit creation", () => {
      // Create multiple audits for the same campaign
      simnet.callPublicFn(
        "audit-system",
        "create-audit-record",
        [
          Cl.stringAscii("CAMPAIGN_001"),
          Cl.stringAscii("DONATION"),
          Cl.uint(1000),
          Cl.stringAscii("First donation")
        ],
        address1
      );

      simnet.callPublicFn(
        "audit-system",
        "create-audit-record",
        [
          Cl.stringAscii("CAMPAIGN_001"),
          Cl.stringAscii("EXPENSE"),
          Cl.uint(500),
          Cl.stringAscii("Campaign expense")
        ],
        address1
      );

      const result = simnet.callReadOnlyFn(
        "audit-system",
        "get-campaign-summary",
        [Cl.stringAscii("CAMPAIGN_001")],
        address1
      );

      expect(result.result).toBeSome();
      const summary = result.result.value;
      expect(summary["total-transactions"]).toBeUint(2);
      expect(summary["total-amount"]).toBeUint(1500);
      expect(summary["pending-audits"]).toBeUint(2);
    });
  });

  describe("Authorized Reviewers", () => {
    it("should allow contract owner to add authorized reviewer", () => {
      const result = simnet.callPublicFn(
        "audit-system",
        "add-authorized-reviewer",
        [Cl.standardPrincipal(address1)],
        deployerAddress
      );
      expect(result.result).toBeOk(Cl.bool(true));

      // Verify reviewer was added
      const checkResult = simnet.callReadOnlyFn(
        "audit-system",
        "is-authorized-reviewer",
        [Cl.standardPrincipal(address1)],
        address1
      );
      expect(checkResult.result).toBeBool(true);
    });

    it("should reject non-owner from adding reviewer", () => {
      const result = simnet.callPublicFn(
        "audit-system",
        "add-authorized-reviewer",
        [Cl.standardPrincipal(address2)],
        address1 // Not the contract owner
      );
      expect(result.result).toBeErr(Cl.uint(100)); // ERR_UNAUTHORIZED
    });

    it("should allow contract owner to remove authorized reviewer", () => {
      // First add a reviewer
      simnet.callPublicFn(
        "audit-system",
        "add-authorized-reviewer",
        [Cl.standardPrincipal(address1)],
        deployerAddress
      );

      // Then remove the reviewer
      const result = simnet.callPublicFn(
        "audit-system",
        "remove-authorized-reviewer",
        [Cl.standardPrincipal(address1)],
        deployerAddress
      );
      expect(result.result).toBeOk(Cl.bool(true));

      // Verify reviewer was removed
      const checkResult = simnet.callReadOnlyFn(
        "audit-system",
        "is-authorized-reviewer",
        [Cl.standardPrincipal(address1)],
        address1
      );
      expect(checkResult.result).toBeBool(false);
    });
  });

  describe("Audit Review Process", () => {
    beforeEach(() => {
      // Create an audit record and add reviewer
      simnet.callPublicFn(
        "audit-system",
        "create-audit-record",
        [
          Cl.stringAscii("CAMPAIGN_001"),
          Cl.stringAscii("DONATION"),
          Cl.uint(1000),
          Cl.stringAscii("Test donation")
        ],
        address1
      );

      simnet.callPublicFn(
        "audit-system",
        "add-authorized-reviewer",
        [Cl.standardPrincipal(address1)],
        deployerAddress
      );
    });

    it("should allow authorized reviewer to review audit", () => {
      const result = simnet.callPublicFn(
        "audit-system",
        "review-audit-record",
        [
          Cl.uint(1),
          Cl.uint(1), // REVIEWED status
          Cl.stringAscii("Audit completed successfully")
        ],
        address1
      );
      expect(result.result).toBeOk(Cl.bool(true));
    });

    it("should reject review from unauthorized user", () => {
      const result = simnet.callPublicFn(
        "audit-system",
        "review-audit-record",
        [
          Cl.uint(1),
          Cl.uint(1), // REVIEWED status
          Cl.stringAscii("Unauthorized review")
        ],
        address2 // Not authorized
      );
      expect(result.result).toBeErr(Cl.uint(100)); // ERR_UNAUTHORIZED
    });

    it("should reject invalid audit ID for review", () => {
      const result = simnet.callPublicFn(
        "audit-system",
        "review-audit-record",
        [
          Cl.uint(999), // Non-existent audit
          Cl.uint(1),
          Cl.stringAscii("Review notes")
        ],
        address1
      );
      expect(result.result).toBeErr(Cl.uint(106)); // ERR_AUDIT_NOT_FOUND
    });

    it("should reject invalid status codes", () => {
      const result = simnet.callPublicFn(
        "audit-system",
        "review-audit-record",
        [
          Cl.uint(1),
          Cl.uint(99), // Invalid status
          Cl.stringAscii("Review notes")
        ],
        address1
      );
      expect(result.result).toBeErr(Cl.uint(103)); // ERR_INVALID_STATUS
    });

    it("should allow sealing reviewed audit", () => {
      // First review the audit
      simnet.callPublicFn(
        "audit-system",
        "review-audit-record",
        [
          Cl.uint(1),
          Cl.uint(1), // REVIEWED status
          Cl.stringAscii("Review completed")
        ],
        address1
      );

      // Then seal it
      const result = simnet.callPublicFn(
        "audit-system",
        "seal-audit-record",
        [Cl.uint(1)],
        address1
      );
      expect(result.result).toBeOk(Cl.bool(true));
    });

    it("should prevent review of sealed audit", () => {
      // Review and seal the audit first
      simnet.callPublicFn(
        "audit-system",
        "review-audit-record",
        [
          Cl.uint(1),
          Cl.uint(1),
          Cl.stringAscii("Review completed")
        ],
        address1
      );

      simnet.callPublicFn(
        "audit-system",
        "seal-audit-record",
        [Cl.uint(1)],
        address1
      );

      // Try to review again
      const result = simnet.callPublicFn(
        "audit-system",
        "review-audit-record",
        [
          Cl.uint(1),
          Cl.uint(1),
          Cl.stringAscii("Another review")
        ],
        address1
      );
      expect(result.result).toBeErr(Cl.uint(107)); // ERR_AUDIT_SEALED
    });
  });

  describe("Status Validation", () => {
    it("should validate audit status correctly", () => {
      // Valid statuses
      const validResult1 = simnet.callReadOnlyFn(
        "audit-system",
        "get-audits-by-status",
        [Cl.uint(0)], // PENDING
        address1
      );
      expect(validResult1.result).toBeSome(Cl.uint(0));

      const validResult2 = simnet.callReadOnlyFn(
        "audit-system",
        "get-audits-by-status",
        [Cl.uint(1)], // REVIEWED
        address1
      );
      expect(validResult2.result).toBeSome(Cl.uint(1));

      // Invalid status
      const invalidResult = simnet.callReadOnlyFn(
        "audit-system",
        "get-audits-by-status",
        [Cl.uint(99)], // Invalid
        address1
      );
      expect(invalidResult.result).toBeNone();
    });
  });
});