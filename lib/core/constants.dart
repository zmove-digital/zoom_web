import 'package:flutter/material.dart';

class AppInfo {
  static const String appName = 'ZOOM';
  static const String tagline = 'Tenha um ZOOM em suas finanças!';
  static const String version = '1.0.0';
}

class SecurityRules {
  static const int pinLength = 4;
  static const int maxPinAttempts = 6;
  static const Duration pinLockout = Duration(minutes: 15);
}

class DbKeys {
  static const String transactions = 'transactions';
  static const String categories = 'categories';
  static const String accounts = 'accounts';
  static const String agenda = 'agenda';
  static const String reminders = 'reminders';
  static const String budgets = 'budgets';
  static const String goals = 'goals';
  static const String settings = 'settings';
  static const String meta = 'meta';
  static const String license = 'license';
}

class NotificationIds {
  static const int backupReminder = 1000;
  static const int alarmBase = 2000;
  static const int overdueReminder = 3000;
}

const List<String> kCurrencyOptions = <String>[
  'BRL',
  'USD',
  'EUR',
  'GBP',
  'ARS',
  'MXN',
  'JPY',
];

const Map<String, String> kCurrencySymbols = <String, String>{
  'BRL': r'R$',
  'USD': r'$',
  'EUR': '€',
  'GBP': '£',
  'ARS': r'$',
  'MXN': r'$',
  'JPY': '¥',
};

/// Ícones sugeridos ao criar ou editar uma categoria.
const List<int> kCategoryIconChoices = <int>[
  0xe318, // casa
  0xe59c, // supermercado
  0xe532, // restaurante
  0xe59a, // compras
  0xe15d, // roupas
  0xe1d5, // transporte
  0xe1d7, // carro
  0xe394, // combustível
  0xe13d, // oficina
  0xe0b2, // dinheiro
  0xe553, // cofrinho
  0xe041, // carteira
  0xe4a1, // pets
  0xe396, // saúde
  0xe37c, // luz
  0xf05a2, // água
  0xe5c6, // telefone
  0xe6e7, // internet
  0xe40d, // cinema
  0xe5e8, // jogos
  0xe559, // estudos
  0xe297, // viagem
  0xe120, // festas
  0xe28d, // academia
  0xe6f2, // trabalho
  0xe13e, // presentes
  0xe0ef, // livros
  0xe2f2, // manutenção
  0xe167, // limpeza
  0xe6c6, // doações
  0xe148, // outros
];

const Map<int, String> kCategoryIconLabels = <int, String>{
  0xe318: 'Casa',
  0xe59c: 'Supermercado',
  0xe532: 'Restaurante',
  0xe59a: 'Compras',
  0xe15d: 'Roupas',
  0xe1d5: 'Transporte',
  0xe1d7: 'Carro',
  0xe394: 'Combustível',
  0xe13d: 'Oficina',
  0xe0b2: 'Dinheiro',
  0xe553: 'Cofrinho',
  0xe041: 'Carteira',
  0xe4a1: 'Pets',
  0xe396: 'Saúde',
  0xe37c: 'Luz',
  0xf05a2: 'Água',
  0xe5c6: 'Telefone',
  0xe6e7: 'Internet',
  0xe40d: 'Cinema',
  0xe5e8: 'Jogos',
  0xe559: 'Estudos',
  0xe297: 'Viagem',
  0xe120: 'Festas',
  0xe28d: 'Academia',
  0xe6f2: 'Trabalho',
  0xe13e: 'Presentes',
  0xe0ef: 'Livros',
  0xe2f2: 'Manutenção',
  0xe167: 'Limpeza',
  0xe6c6: 'Doações',
  0xe148: 'Outros',
};

/// Figurinhas (emojis) sugeridas para personalizar uma categoria.
const List<String> kCategoryStickers = <String>[
  '🛒',
  '🍔',
  '🍕',
  '☕',
  '🏠',
  '🚗',
  '🚌',
  '⛽',
  '🔧',
  '💊',
  '🏥',
  '💡',
  '💧',
  '📱',
  '📶',
  '🐶',
  '🐱',
  '👕',
  '🛍️',
  '🎬',
  '🎮',
  '📚',
  '✈️',
  '🎂',
  '🏋️',
  '💼',
  '🎁',
  '💰',
  '💵',
  '🏦',
  '🎵',
  '⚽',
  '🌱',
  '🧹',
  '❤️',
  '✨',
];

const Map<int, IconData> kIconsByCodePoint = <int, IconData>{
  0xe59c: IconData(0xe59c, fontFamily: 'MaterialIcons'),
  0xe7fd: IconData(0xe7fd, fontFamily: 'MaterialIcons'),
  0xe8a1: IconData(0xe8a1, fontFamily: 'MaterialIcons'),
  0xe56b: IconData(0xe56b, fontFamily: 'MaterialIcons'),
  0xe531: IconData(0xe531, fontFamily: 'MaterialIcons'),
  0xe54c: IconData(0xe54c, fontFamily: 'MaterialIcons'),
  0xe1d5: IconData(0xe1d5, fontFamily: 'MaterialIcons'),
  0xe571: IconData(0xe571, fontFamily: 'MaterialIcons'),
  0xe7f4: IconData(0xe7f4, fontFamily: 'MaterialIcons'),
  0xe1b1: IconData(0xe1b1, fontFamily: 'MaterialIcons'),
  0xe8f7: IconData(0xe8f7, fontFamily: 'MaterialIcons'),
  0xe3b0: IconData(0xe3b0, fontFamily: 'MaterialIcons'),
  0xe0b0: IconData(0xe0b0, fontFamily: 'MaterialIcons'),
  0xe6c3: IconData(0xe6c3, fontFamily: 'MaterialIcons'),
  0xe30a: IconData(0xe30a, fontFamily: 'MaterialIcons'),
  0xe4bd: IconData(0xe4bd, fontFamily: 'MaterialIcons'),
  0xe7e9: IconData(0xe7e9, fontFamily: 'MaterialIcons'),
  0xe88a: IconData(0xe88a, fontFamily: 'MaterialIcons'),
  0xe37c: IconData(0xe37c, fontFamily: 'MaterialIcons'),
  0xf05a2: IconData(0xf05a2, fontFamily: 'MaterialIcons'),
  0xe6e7: IconData(0xe6e7, fontFamily: 'MaterialIcons'),
  0xe5c6: IconData(0xe5c6, fontFamily: 'MaterialIcons'),
  0xe13d: IconData(0xe13d, fontFamily: 'MaterialIcons'),
  0xe2f2: IconData(0xe2f2, fontFamily: 'MaterialIcons'),
  0xe263: IconData(0xe263, fontFamily: 'MaterialIcons'),
  0xe53d: IconData(0xe53d, fontFamily: 'MaterialIcons'),
  0xe530: IconData(0xe530, fontFamily: 'MaterialIcons'),
  0xe501: IconData(0xe501, fontFamily: 'MaterialIcons'),
  0xe265: IconData(0xe265, fontFamily: 'MaterialIcons'),
  0xe8b6: IconData(0xe8b6, fontFamily: 'MaterialIcons'),
  0xe5d3: IconData(0xe5d3, fontFamily: 'MaterialIcons'),
  0xe0b2: IconData(0xe0b2, fontFamily: 'MaterialIcons'),
  0xe553: IconData(0xe553, fontFamily: 'MaterialIcons'),
  0xe4a1: IconData(0xe4a1, fontFamily: 'MaterialIcons'),
  0xe394: IconData(0xe394, fontFamily: 'MaterialIcons'),
  0xe396: IconData(0xe396, fontFamily: 'MaterialIcons'),
  0xe318: IconData(0xe318, fontFamily: 'MaterialIcons'),
  0xe532: IconData(0xe532, fontFamily: 'MaterialIcons'),
  0xe59a: IconData(0xe59a, fontFamily: 'MaterialIcons'),
  0xe15d: IconData(0xe15d, fontFamily: 'MaterialIcons'),
  0xe1d7: IconData(0xe1d7, fontFamily: 'MaterialIcons'),
  0xe041: IconData(0xe041, fontFamily: 'MaterialIcons'),
  0xe40d: IconData(0xe40d, fontFamily: 'MaterialIcons'),
  0xe5e8: IconData(0xe5e8, fontFamily: 'MaterialIcons'),
  0xe559: IconData(0xe559, fontFamily: 'MaterialIcons'),
  0xe297: IconData(0xe297, fontFamily: 'MaterialIcons'),
  0xe120: IconData(0xe120, fontFamily: 'MaterialIcons'),
  0xe28d: IconData(0xe28d, fontFamily: 'MaterialIcons'),
  0xe6f2: IconData(0xe6f2, fontFamily: 'MaterialIcons'),
  0xe13e: IconData(0xe13e, fontFamily: 'MaterialIcons'),
  0xe0ef: IconData(0xe0ef, fontFamily: 'MaterialIcons'),
  0xe167: IconData(0xe167, fontFamily: 'MaterialIcons'),
  0xe6c6: IconData(0xe6c6, fontFamily: 'MaterialIcons'),
  0xe148: IconData(0xe148, fontFamily: 'MaterialIcons'),
};

const List<String> kPaletteHex = <String>[
  'FF6B6B',
  'FFD166',
  '06D6A0',
  '4ECDC4',
  '457B9D',
  'A06CD5',
  'F78FB3',
  'F8961E',
  '43AA8B',
  '577590',
  'EF476F',
  '118AB2',
];

const Color kDefaultSeed = Color(0xFF6C5CE7);

const List<Color> kHeroGradient = <Color>[
  Color(0xFF8B5CF6),
  Color(0xFF6D28D9),
  Color(0xFF4C1D95),
];
