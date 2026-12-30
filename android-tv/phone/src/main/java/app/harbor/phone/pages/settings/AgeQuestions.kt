package app.harbor.phone.pages.settings

import app.harbor.core.base.trKey

/** What any adult knows, asked before adult addons are shown (AgeQuestions.swift). */
internal class AgeQuestion(val words: String, val options: List<String>, val right: Int) {
    companion object {
        val all: List<AgeQuestion> = listOf(
        AgeQuestion(trKey("Giving \"two weeks' notice\" at a job means:"),
              listOf(trKey("Booking two weeks of holiday"), trKey("Telling your boss you're quitting"), trKey("Starting a probation period"), trKey("Demanding a raise within 14 days")), 1),
        AgeQuestion(trKey("A landlord asks for a \"deposit\" before move-in. What's it for?"),
              listOf(trKey("Pre-paying the last month's rent"), trKey("A property registration tax"), trKey("Cover for damage when you leave"), trKey("Fee to the listing agent")), 2),
        AgeQuestion(trKey("Your account goes \"overdrawn\". What happened?"),
              listOf(trKey("You earned interest above the limit"), trKey("You spent past your balance"), trKey("You hit the savings ceiling"), trKey("Your bank locked the account")), 1),
        AgeQuestion(trKey("\"Compound\" interest is calculated on:"),
              listOf(trKey("Only the original sum borrowed"), trKey("Sum borrowed plus earned interest"), trKey("A fixed amount every month"), trKey("Whatever's left at year-end")), 1),
        AgeQuestion(trKey("You make an insurance claim. Before the insurer pays out, you usually:"),
              listOf(trKey("Get all your past payments refunded"), trKey("Pay a set amount yourself first"), trKey("Receive a loyalty bonus instead"), trKey("Have the policy cancelled automatically")), 1),
        AgeQuestion(trKey("Friend asks you to \"co-sign\" a loan. You agree to:"),
              listOf(trKey("Split the borrowed amount equally"), trKey("Pay if the friend defaults"), trKey("Witness the contract only"), trKey("Receive interest from the friend")), 1),
        AgeQuestion(trKey("You buy something \"in installments\". That means you:"),
              listOf(trKey("Pay a one-time fee to reserve it"), trKey("Pay the total in smaller amounts over time"), trKey("Get a discount for paying early"), trKey("Lease it and return it after a while")), 1),
        AgeQuestion(trKey("A bill is set up via \"direct debit\". The biller can:"),
              listOf(trKey("Charge a one-time fee only"), trKey("Pull money on a schedule"), trKey("Reverse old transactions"), trKey("Convert your currency")), 1),
        AgeQuestion(trKey("A mortgage is essentially:"),
              listOf(trKey("Insurance that covers the home"), trKey("A loan tied to the property"), trKey("An agreement between landlord and tenant"), trKey("A yearly property tax bill")), 1),
        AgeQuestion(trKey("You only ever pay the minimum on a credit card each month. Over time you:"),
              listOf(trKey("Pay no interest as long as the minimum is met"), trKey("Owe more, because interest keeps building on the rest"), trKey("Clear the balance in equal monthly steps"), trKey("Lower the card's interest rate automatically")), 1),
        AgeQuestion(trKey("The economy has \"inflation\". What's happening?"),
              listOf(trKey("GDP is shrinking"), trKey("Prices are rising overall"), trKey("Currency is gaining strength"), trKey("Unemployment is climbing")), 1),
        AgeQuestion(trKey("A document needs to be \"notarised\". You take it to someone who will:"),
              listOf(trKey("Translate it into another language"), trKey("Verify and witness the signing"), trKey("File it with the government"), trKey("Legally enforce it")), 1),
        AgeQuestion(trKey("You're given \"power of attorney\" for a relative. You can:"),
              listOf(trKey("Inherit their property automatically"), trKey("Make decisions on their behalf"), trKey("Practise law in court for them"), trKey("Override their existing will")), 1),
        AgeQuestion(trKey("A laid-off employee receives \"severance\". That's:"),
              listOf(trKey("The standard year-end bonus"), trKey("A payout when employment ends"), trKey("A retirement-fund withdrawal"), trKey("The signing bonus from year one")), 1),
        AgeQuestion(trKey("A will names someone as \"executor\". Their job is to:"),
              listOf(trKey("Inherit the largest share"), trKey("Settle the estate's affairs"), trKey("Witness the signing only"), trKey("Approve the will in court")), 1),
        AgeQuestion(trKey("Your payslip shows \"gross\" and \"net\" pay. Net is:"),
              listOf(trKey("The hourly rate"), trKey("What lands in your bank"), trKey("Just the bonus portion"), trKey("The same as gross")), 1),
        AgeQuestion(trKey("You sign an \"NDA\" with a company. You're agreeing to:"),
              listOf(trKey("Not quit without long notice"), trKey("Not share their confidential info"), trKey("Waive any overtime claim"), trKey("Relocate if they ask")), 1),
        AgeQuestion(trKey("Interest rate on a loan is shown as a percentage. It tells you:"),
              listOf(trKey("How many months the loan lasts"), trKey("The cost of borrowing per year"), trKey("The bank's quarterly profit"), trKey("Total fees in fixed dollars")), 1),
        AgeQuestion(trKey("A charge on your bank app sits as \"pending\" for a day. The merchant is:"),
              listOf(trKey("Reversing it back to you"), trKey("Holding the funds before settling"), trKey("Charging double next week"), trKey("Refusing the transaction")), 1),
        AgeQuestion(trKey("Your boss says \"submit your timesheet by Friday\". You're recording:"),
              listOf(trKey("Receipts for expenses"), trKey("Hours you worked this week"), trKey("Your holiday plans"), trKey("A complaint to HR")), 1),
        AgeQuestion(trKey("A new job's salary is \"pro-rated\" because you start mid-year. You'll receive:"),
              listOf(trKey("The full annual amount upfront"), trKey("A share matching your months worked"), trKey("Double pay to catch you up"), trKey("Nothing until next year begins")), 1),
        AgeQuestion(trKey("A subscription \"auto-renews\" at the end of the term. That means:"),
              listOf(trKey("It pauses until you reactivate"), trKey("It charges you for another period"), trKey("The price drops by half"), trKey("It cancels and refunds")), 1),
        AgeQuestion(trKey("A job offer's compensation is described as \"competitive\". That tells you:"),
              listOf(trKey("You'll compete with peers for it"), trKey("It's broadly in line with the market"), trKey("It changes every quarter"), trKey("It's commission-only")), 1),
        AgeQuestion(trKey("You file a tax return as a \"sole proprietor\" or self-employed. You owe tax on:"),
              listOf(trKey("Only the cash you withdrew"), trKey("Your business profit"), trKey("The total revenue"), trKey("Whatever's in your bank account")), 1),
        )
    }
}
