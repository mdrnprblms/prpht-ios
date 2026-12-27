//
//  FriendsDemo.swift
//  prpht
//
//  Extra friends' bets. DemoData.swift is generated from the web app's
//  index.html and left untouched, and the seventeen bets in it pile onto five
//  matches — every other fixture on the run-in map showed a bare orb reading
//  "0 BETS". These spread the same six friends across the rest of the card so
//  the timeline reads like a group actually betting its way through the week.
//
//  Selection names and prices match the fixture they hang off, so "Copy £1"
//  resolves to the real market rather than inventing one.
//

import Foundation

let extraFriendBets: [FriendBet] = [
    // Tonight — the villa
    FriendBet(who: "Priya", ago: "4m", matchId: "li1", selection: "Marco",
              match: "Next Boy Dumped", odds: 4, line: "Marco to be the next boy dumped from the island", note: "he has done himself no favours"),
    FriendBet(who: "Aoife", ago: "6m", matchId: "li2", selection: "Cassie",
              match: "Next Girl Dumped", odds: 3, line: "Cassie to be the next girl dumped from the island", note: "she has not spoken in four episodes"),
    FriendBet(who: "Dee", ago: "12m", matchId: "li1", selection: "Reece",
              match: "Next Boy Dumped", odds: 3, line: "Reece to be the next boy dumped from the island", note: "the girls have turned"),

    // Today — the racing
    FriendBet(who: "Dee", ago: "7m", matchId: "r2", selection: "Galopin Des Champs",
              match: "Gold Cup", odds: 1.8, line: "Galopin Des Champs to win the Cheltenham Gold Cup", note: "banker of the day"),
    FriendBet(who: "Marcus", ago: "13m", matchId: "r2", selection: "Fastorslow",
              match: "Gold Cup", odds: 5, line: "Fastorslow to win the Cheltenham Gold Cup", note: "he has the ground for it"),
    FriendBet(who: "Simon", ago: "18m", matchId: "r1", selection: "Auguste Rodin",
              match: "King George VI Stakes", odds: 2.5, line: "Auguste Rodin to win the King George VI Stakes", note: "back on song at Ascot"),
    FriendBet(who: "Tom", ago: "26m", matchId: "r1", selection: "Luxembourg",
              match: "King George VI Stakes", odds: 6.5, line: "Luxembourg to win the King George VI Stakes", note: "each way and forget about it"),
    FriendBet(who: "Aoife", ago: "34m", matchId: "r3", selection: "City Of Troy",
              match: "Guineas Stakes", odds: 2.1, line: "City Of Troy to win the Guineas Stakes", note: "best horse in the race, simple"),

    // Tomorrow — Goodwood and York
    FriendBet(who: "Priya", ago: "41m", matchId: "r5", selection: "Paddington",
              match: "Sussex Stakes", odds: 1.5, line: "Paddington to win the Sussex Stakes", note: "short but certain"),
    FriendBet(who: "Simon", ago: "48m", matchId: "r5", selection: "Inspiral",
              match: "Sussex Stakes", odds: 4.5, line: "Inspiral to win the Sussex Stakes", note: "taking on Paddington, sue me"),
    FriendBet(who: "Marcus", ago: "55m", matchId: "r6", selection: "King Of Steel",
              match: "Juddmonte International", odds: 5.5, line: "King Of Steel to win the Juddmonte International", note: "York is made for him"),

    // The weekend football
    FriendBet(who: "Dee", ago: "1h", matchId: "f3", selection: "Barcelona",
              match: "Barcelona v Real Madrid", odds: 2.5, line: "Barcelona to win El Clasico within 90 minutes", note: "at home in this form"),
    FriendBet(who: "Tom", ago: "1h", matchId: "f3", selection: "Real Madrid",
              match: "Barcelona v Real Madrid", odds: 2.9, line: "Real Madrid to win away at the Nou Camp", note: "they always find a way"),
    FriendBet(who: "Aoife", ago: "2h", matchId: "f3", selection: "Draw",
              match: "Barcelona v Real Madrid", odds: 3.3, line: "El Clasico to finish all square", note: "3-3 and everyone goes home happy"),
    FriendBet(who: "Simon", ago: "2h", matchId: "f5", selection: "Juventus",
              match: "Juventus v AC Milan", odds: 2.4, line: "Juventus to beat AC Milan within 90 minutes", note: "1-0 Juve, obviously"),
    FriendBet(who: "Priya", ago: "2h", matchId: "f6", selection: "Marseille",
              match: "PSG v Marseille", odds: 6.5, line: "Marseille to win away in Paris", note: "Le Classique is chaos, take the price"),

    // Tennis
    FriendBet(who: "Marcus", ago: "3h", matchId: "t2", selection: "Sinner",
              match: "Sinner v Medvedev", odds: 1.8, line: "Jannik Sinner to beat Daniil Medvedev at the US Open", note: "he does not miss any more"),
    FriendBet(who: "Dee", ago: "3h", matchId: "t2", selection: "Medvedev",
              match: "Sinner v Medvedev", odds: 2, line: "Daniil Medvedev to beat Jannik Sinner at the US Open", note: "five hours, standing five metres behind the baseline"),
    FriendBet(who: "Aoife", ago: "3h", matchId: "t3", selection: "Swiatek",
              match: "Swiatek v Sabalenka", odds: 1.4, line: "Iga Swiatek to beat Aryna Sabalenka at Roland Garros", note: "on clay this is not a bet, it is a fact"),
    FriendBet(who: "Tom", ago: "4h", matchId: "t4", selection: "Gauff",
              match: "Gauff v Rybakina", odds: 2.1, line: "Coco Gauff to beat Elena Rybakina in Melbourne", note: "she has grown up quick"),
    FriendBet(who: "Simon", ago: "4h", matchId: "t6", selection: "Pegula",
              match: "Jabeur v Pegula", odds: 1.6, line: "Jessica Pegula to beat Ons Jabeur at Indian Wells", note: "boring money is still money"),

    // Cricket
    FriendBet(who: "Priya", ago: "4h", matchId: "c1", selection: "England",
              match: "England v Australia", odds: 2.8, line: "England to beat Australia in the Ashes test", note: "hope over experience, as always"),
    FriendBet(who: "Marcus", ago: "5h", matchId: "c1", selection: "Australia",
              match: "England v Australia", odds: 2.2, line: "Australia to beat England in the Ashes test", note: "sorry Priya"),
    FriendBet(who: "Dee", ago: "5h", matchId: "c2", selection: "India",
              match: "India v Pakistan", odds: 1.6, line: "India to beat Pakistan at the T20 World Cup", note: "the batting is ridiculous"),
    FriendBet(who: "Aoife", ago: "6h", matchId: "c3", selection: "Chennai",
              match: "Chennai v Mumbai", odds: 1.9, line: "Chennai Super Kings to beat the Mumbai Indians", note: "yellow army"),

    // Basketball
    FriendBet(who: "Tom", ago: "6h", matchId: "b1", selection: "Warriors",
              match: "Lakers v Warriors", odds: 1.75, line: "The Warriors to beat the Lakers", note: "Curry from the car park"),
    FriendBet(who: "Simon", ago: "7h", matchId: "b2", selection: "Celtics",
              match: "Celtics v Heat", odds: 1.5, line: "The Celtics to beat the Heat", note: "too deep a squad"),
    FriendBet(who: "Priya", ago: "7h", matchId: "b4", selection: "Nuggets",
              match: "Nuggets v Suns", odds: 1.85, line: "The Nuggets to beat the Suns", note: "Jokic does what he likes"),
    FriendBet(who: "Marcus", ago: "8h", matchId: "b3", selection: "Real Madrid",
              match: "Real Madrid v Olympiacos", odds: 1.65, line: "Real Madrid to beat Olympiacos in the EuroLeague", note: "EuroLeague at 7pm is elite television"),

    // Later in the week
    FriendBet(who: "Dee", ago: "9h", matchId: "c5", selection: "Perth Scorchers",
              match: "Perth Scorchers v Sydney Sixers", odds: 1.75, line: "Perth Scorchers to beat the Sydney Sixers", note: "up at 3am for this, no regrets"),
    FriendBet(who: "Aoife", ago: "10h", matchId: "li3", selection: "Dumping & bombshell",
              match: "Tonight in the Villa", odds: 21, line: "Aidan to be dumped and a bombshell to walk in on the same episode", note: "they always do both at once"),
]

/// Everything the app treats as friends' activity: the generated feed plus the
/// extras, newest first so the friends carousel still reads as a timeline.
let allFriendBets: [FriendBet] = (friendsFeedData + extraFriendBets)
    .sorted { agoMinutes($0.ago) < agoMinutes($1.ago) }

/// "11m" / "2h" / "1d" -> minutes. Only used for ordering the demo feed.
private func agoMinutes(_ s: String) -> Int {
    let t = s.lowercased()
    let n = Int(t.filter(\.isNumber)) ?? 0
    if t.hasSuffix("h") { return n * 60 }
    if t.hasSuffix("d") { return n * 1440 }
    return n
}

/// DemoData is generated, so the conformance the sheet presentation needs is
/// added here rather than there. `id` is already on the struct.
extension Conversation: Identifiable {}
