import SwiftData
import Foundation

// MARK: - W-2 Record (per person, per year)

@Model
class W2Record {
    var id: UUID
    var year: Int
    var owner: String
    var grossIncome: Double
    /// Federal income tax withheld (Box 2)
    var federalWithheld: Double
    /// State income tax withheld (Box 17)
    var stateWithheld: Double
    var socialSecurityTax: Double
    var medicareTax: Double
    /// 401k contributions (pre-tax)
    var contribution401k: Double
    /// HSA contributions (pre-tax)
    var contributionHSA: Double
    /// Other pre-tax deductions
    var otherPreTaxDeductions: Double

    /// Total pre-tax deductions
    var totalPreTaxDeductions: Double {
        contribution401k + contributionHSA + otherPreTaxDeductions
    }

    /// Payroll taxes withheld on this W-2
    var payrollTax: Double {
        socialSecurityTax + medicareTax
    }

    /// Total taxes withheld on this W-2
    var totalWithheld: Double {
        federalWithheld + stateWithheld + socialSecurityTax + medicareTax
    }

    /// Total compensation including pre-tax deductions
    var totalComp: Double {
        grossIncome + totalPreTaxDeductions
    }

    init(year: Int, owner: String, grossIncome: Double,
         federalWithheld: Double = 0, stateWithheld: Double = 0,
         socialSecurityTax: Double = 0, medicareTax: Double = 0,
         contribution401k: Double = 0, contributionHSA: Double = 0,
         otherPreTaxDeductions: Double = 0) {
        self.id = UUID()
        self.year = year
        self.owner = owner
        self.grossIncome = grossIncome
        self.federalWithheld = federalWithheld
        self.stateWithheld = stateWithheld
        self.socialSecurityTax = socialSecurityTax
        self.medicareTax = medicareTax
        self.contribution401k = contribution401k
        self.contributionHSA = contributionHSA
        self.otherPreTaxDeductions = otherPreTaxDeductions
    }
}

// MARK: - Tax Return (per year, household-level)

enum FilingStatus: String, Codable, CaseIterable {
    case single = "Single"
    case marriedJoint = "Married Filing Jointly"
    case marriedSeparate = "Married Filing Separately"
    case headOfHousehold = "Head of Household"

    var shortLabel: String {
        switch self {
        case .single: return "Single"
        case .marriedJoint: return "Joint"
        case .marriedSeparate: return "Separate"
        case .headOfHousehold: return "HoH"
        }
    }
}

@Model
class TaxReturn {
    var id: UUID
    var year: Int
    var filingStatus: FilingStatus
    /// Combined household gross income (from all W-2s + other income)
    var grossIncome: Double
    var federalTax: Double
    var stateTax: Double
    var localTax: Double
    var socialSecurityTax: Double
    var medicareTax: Double
    var otherTax: Double
    /// Standard or itemized deductions taken
    var deductions: Double
    /// Other income (rental, stock gains, dividends, etc.)
    var otherIncome: Double
    /// Federal refund (+) or owed (-)
    var federalRefund: Double
    /// State refund (+) or owed (-)
    var stateRefund: Double

    /// Combined refund/owed for backward compat
    var refundOrOwed: Double {
        federalRefund + stateRefund
    }

    /// Actual federal tax paid (withheld minus refund, or plus amount owed)
    var actualFederalTax: Double {
        federalTax - federalRefund
    }

    /// Actual state tax paid
    var actualStateTax: Double {
        stateTax - stateRefund
    }

    /// Total tax actually paid (after refunds/payments)
    var totalTax: Double {
        actualFederalTax + actualStateTax + localTax + socialSecurityTax + medicareTax + otherTax
    }

    var totalIncomeTax: Double {
        actualFederalTax + actualStateTax + localTax + otherTax
    }

    var netIncome: Double {
        grossIncome - totalTax
    }

    var effectiveTaxRate: Double {
        grossIncome > 0 ? (totalTax / grossIncome) * 100 : 0
    }

    init(year: Int, filingStatus: FilingStatus = .marriedJoint,
         grossIncome: Double = 0,
         federalTax: Double = 0, stateTax: Double = 0,
         localTax: Double = 0, socialSecurityTax: Double = 0,
         medicareTax: Double = 0, otherTax: Double = 0,
         deductions: Double = 0, otherIncome: Double = 0,
         federalRefund: Double = 0, stateRefund: Double = 0) {
        self.id = UUID()
        self.year = year
        self.filingStatus = filingStatus
        self.grossIncome = grossIncome
        self.federalTax = federalTax
        self.stateTax = stateTax
        self.localTax = localTax
        self.socialSecurityTax = socialSecurityTax
        self.medicareTax = medicareTax
        self.otherTax = otherTax
        self.deductions = deductions
        self.otherIncome = otherIncome
        self.federalRefund = federalRefund
        self.stateRefund = stateRefund
    }
}

// MARK: - Other Income (rental, stock gains, dividends, etc.)

enum OtherIncomeCategory: String, Codable, CaseIterable {
    case rentalIncome = "Rental Income"
    case stockGains = "Stock Gains"
    case dividends = "Dividends"
    case interest = "Interest"
    case sideIncome = "Side Income"
    case other = "Other"

    var emoji: String {
        switch self {
        case .rentalIncome: return "🏠"
        case .stockGains: return "📈"
        case .dividends: return "💰"
        case .interest: return "🏦"
        case .sideIncome: return "💼"
        case .other: return "📋"
        }
    }
}

@Model
class OtherIncome {
    var id: UUID
    var year: Int
    var category: OtherIncomeCategory
    var amount: Double
    var note: String

    init(year: Int, category: OtherIncomeCategory, amount: Double, note: String = "") {
        self.id = UUID()
        self.year = year
        self.category = category
        self.amount = amount
        self.note = note
    }
}
