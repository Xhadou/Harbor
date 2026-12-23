import HarborKit

/// What any adult knows, asked before adult addons are shown (age-gate-modal.tsx).
struct AgeQuestion {
    let words: String
    let options: [String]
    let right: Int

    private init(_ words: String, _ options: [String], _ right: Int) { (self.words, self.options, self.right) = (words, options, right) }

    static let all: [AgeQuestion] = [
        .init(trKey("Giving \"two weeks' notice\" at a job means:"),
              [trKey("Booking two weeks of holiday"), trKey("Telling your boss you're quitting"), trKey("Starting a probation period"), trKey("Demanding a raise within 14 days")], 1),
        .init(trKey("A landlord asks for a \"deposit\" before move-in. What's it for?"),
              [trKey("Pre-paying the last month's rent"), trKey("A property registration tax"), trKey("Cover for damage when you leave"), trKey("Fee to the listing agent")], 2),
        .init(trKey("Your account goes \"overdrawn\". What happened?"),
              [trKey("You earned interest above the limit"), trKey("You spent past your balance"), trKey("You hit the savings ceiling"), trKey("Your bank locked the account")], 1),
        .init(trKey("\"Compound\" interest is calculated on:"),
              [trKey("Only the original sum borrowed"), trKey("Sum borrowed plus earned interest"), trKey("A fixed amount every month"), trKey("Whatever's left at year-end")], 1),
        .init(trKey("You make an insurance claim. Before the insurer pays out, you usually:"),
              [trKey("Get all your past payments refunded"), trKey("Pay a set amount yourself first"), trKey("Receive a loyalty bonus instead"), trKey("Have the policy cancelled automatically")], 1),
        .init(trKey("Friend asks you to \"co-sign\" a loan. You agree to:"),
              [trKey("Split the borrowed amount equally"), trKey("Pay if the friend defaults"), trKey("Witness the contract only"), trKey("Receive interest from the friend")], 1),
        .init(trKey("You buy something \"in installments\". That means you:"),
              [trKey("Pay a one-time fee to reserve it"), trKey("Pay the total in smaller amounts over time"), trKey("Get a discount for paying early"), trKey("Lease it and return it after a while")], 1),
        .init(trKey("A bill is set up via \"direct debit\". The biller can:"),
              [trKey("Charge a one-time fee only"), trKey("Pull money on a schedule"), trKey("Reverse old transactions"), trKey("Convert your currency")], 1),
        .init(trKey("A mortgage is essentially:"),
              [trKey("Insurance that covers the home"), trKey("A loan tied to the property"), trKey("An agreement between landlord and tenant"), trKey("A yearly property tax bill")], 1),
        .init(trKey("You only ever pay the minimum on a credit card each month. Over time you:"),
              [trKey("Pay no interest as long as the minimum is met"), trKey("Owe more, because interest keeps building on the rest"), trKey("Clear the balance in equal monthly steps"), trKey("Lower the card's interest rate automatically")], 1),
        .init(trKey("The economy has \"inflation\". What's happening?"),
              [trKey("GDP is shrinking"), trKey("Prices are rising overall"), trKey("Currency is gaining strength"), trKey("Unemployment is climbing")], 1),
        .init(trKey("A document needs to be \"notarised\". You take it to someone who will:"),
              [trKey("Translate it into another language"), trKey("Verify and witness the signing"), trKey("File it with the government"), trKey("Legally enforce it")], 1),
        .init(trKey("You're given \"power of attorney\" for a relative. You can:"),
              [trKey("Inherit their property automatically"), trKey("Make decisions on their behalf"), trKey("Practise law in court for them"), trKey("Override their existing will")], 1),
        .init(trKey("A laid-off employee receives \"severance\". That's:"),
              [trKey("The standard year-end bonus"), trKey("A payout when employment ends"), trKey("A retirement-fund withdrawal"), trKey("The signing bonus from year one")], 1),
        .init(trKey("A will names someone as \"executor\". Their job is to:"),
              [trKey("Inherit the largest share"), trKey("Settle the estate's affairs"), trKey("Witness the signing only"), trKey("Approve the will in court")], 1),
        .init(trKey("Your payslip shows \"gross\" and \"net\" pay. Net is:"),
              [trKey("The hourly rate"), trKey("What lands in your bank"), trKey("Just the bonus portion"), trKey("The same as gross")], 1),
        .init(trKey("You sign an \"NDA\" with a company. You're agreeing to:"),
              [trKey("Not quit without long notice"), trKey("Not share their confidential info"), trKey("Waive any overtime claim"), trKey("Relocate if they ask")], 1),
        .init(trKey("Interest rate on a loan is shown as a percentage. It tells you:"),
              [trKey("How many months the loan lasts"), trKey("The cost of borrowing per year"), trKey("The bank's quarterly profit"), trKey("Total fees in fixed dollars")], 1),
        .init(trKey("A charge on your bank app sits as \"pending\" for a day. The merchant is:"),
              [trKey("Reversing it back to you"), trKey("Holding the funds before settling"), trKey("Charging double next week"), trKey("Refusing the transaction")], 1),
        .init(trKey("Your boss says \"submit your timesheet by Friday\". You're recording:"),
              [trKey("Receipts for expenses"), trKey("Hours you worked this week"), trKey("Your holiday plans"), trKey("A complaint to HR")], 1),
        .init(trKey("A new job's salary is \"pro-rated\" because you start mid-year. You'll receive:"),
              [trKey("The full annual amount upfront"), trKey("A share matching your months worked"), trKey("Double pay to catch you up"), trKey("Nothing until next year begins")], 1),
        .init(trKey("A subscription \"auto-renews\" at the end of the term. That means:"),
              [trKey("It pauses until you reactivate"), trKey("It charges you for another period"), trKey("The price drops by half"), trKey("It cancels and refunds")], 1),
        .init(trKey("A job offer's compensation is described as \"competitive\". That tells you:"),
              [trKey("You'll compete with peers for it"), trKey("It's broadly in line with the market"), trKey("It changes every quarter"), trKey("It's commission-only")], 1),
        .init(trKey("You file a tax return as a \"sole proprietor\" or self-employed. You owe tax on:"),
              [trKey("Only the cash you withdrew"), trKey("Your business profit"), trKey("The total revenue"), trKey("Whatever's in your bank account")], 1),
    ]
}
