//
//  ChatMessage.swift
//  KitabimAI
//
//



import Foundation

struct ChatMessage: Identifiable {
    let id = UUID()
    let text: String
    let isUser: Bool
}
