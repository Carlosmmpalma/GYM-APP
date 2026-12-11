import '../../domain/entities/role.dart';

/// O papel de alguém, em português.
///
/// A lista da equipa e a ficha mostravam o nome interno: "instructor",
/// "manager".
String roleLabel(Role role) => switch (role) {
      Role.member => 'Aluno',
      Role.instructor => 'Instrutor',
      Role.manager => 'Gestor',
    };

String rolesLabel(Iterable<Role> roles) =>
    (roles.map(roleLabel).toList()..sort()).join(' e ');
