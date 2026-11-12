// O texto da política de privacidade, em Dart puro.
//
// Vive aqui, e não dentro do ecrã, porque tem DOIS consumidores que
// têm de mostrar exatamente a mesma coisa:
//
//  * `PrivacyPolicyScreen`, dentro da app — a versão sobre a qual o
//    consentimento é registado (`kPrivacyPolicyVersion`);
//  * `paginaDePrivacidade()`, a página web em `/privacidade/`, que é o
//    endereço público que as lojas exigem para a ficha da app.
//
// Sem Flutter e sem `dart:ui` de propósito: o gerador da página
// (`tool/gerar_politica.dart`) corre com `dart run`, que não carrega
// nada do Flutter. Também é o que obriga a que isto seja só texto.
//
// Mexer aqui obriga a duas coisas, e o teste
// `privacy_policy_page_test.dart` falha enquanto a segunda não for
// feita: subir `kPrivacyPolicyVersion` se o tratamento mudou, e
// regenerar a página (`dart run tool/gerar_politica.dart`).

/// O texto, em secções.
///
/// Cada afirmação aqui é verificável no código — e onde o código mudar, o
/// texto tem de mudar com ele. Os sítios que sustentam cada parte estão
/// nos comentários, para quem vier a seguir saber onde confirmar.
List<(String, List<String>)> politicaDePrivacidade(
  String estudio,
  String emailEstudio,
) {
  final contacto = emailEstudio.isEmpty
      ? 'pelos contactos do estúdio'
      : 'para $emailEstudio';
  return [
    (
      'Quem trata os teus dados',
      [
        '$estudio é o responsável pelo tratamento: é quem decide que '
            'dados são recolhidos e para quê. A app é a ferramenta que o '
            'estúdio usa para isso.',
        'Para qualquer questão sobre os teus dados, ou para exercer '
            'qualquer um dos direitos descritos abaixo, fala com o '
            'estúdio $contacto.',
      ],
    ),
    (
      'Que dados são guardados',
      [
        // `MemberSummary` + `StaffPrivateProfile`.
        'Identificação e contacto: nome, número de sócio, telefone, '
            'email, data de nascimento, morada, NIF e um contacto de '
            'emergência. Estes dados são introduzidos pelo estúdio quando '
            'te inscreves.',
        // `bookings`, `attendance`, `usage`.
        'Atividade no estúdio: as tuas marcações, as presenças e faltas '
            'registadas pelo instrutor, e a contagem de utilizações da '
            'semana para o limite do teu plano.',
        // `subscriptions`, `paymentRecords`.
        'Plano e mensalidades: o plano que contrataste, o preço acordado, '
            'e o estado de cada mensalidade.',
        // `workoutSessions`, `loadHistory`, `planEntries`.
        'Treino: o plano de treino que o instrutor te prescreve, os '
            'treinos que fazes e as cargas que registas.',
        // Storage `avatars/`.
        'Fotografia de perfil, se escolheres ter uma.',
        // `assessments` — artigo 9.º.
        'Avaliações físicas — peso, altura, massa gorda, gordura '
            'visceral, pressão arterial e frequência cardíaca. Estes são '
            'dados de saúde e só são recolhidos se autorizares '
            'expressamente (ver abaixo).',
      ],
    ),
    (
      'Para que servem, e com que fundamento',
      [
        'A maior parte destes dados é tratada para **executar o contrato** '
            'entre ti e o estúdio: sem eles não é possível inscrever-te, '
            'deixar-te marcar treinos, controlar o limite do teu plano ou '
            'cobrar a mensalidade.',
        'Os registos de pagamento são também conservados por **obrigação '
            'legal** — a lei fiscal obriga o estúdio a guardar a '
            'contabilidade.',
        'As **avaliações físicas** são a exceção e têm fundamento '
            'próprio: o teu **consentimento explícito**, dado no ecrã de '
            'privacidade da app e revogável no mesmo sítio. Podes usar a '
            'app inteira — marcar aulas, treinar, pagar — sem autorizar '
            'avaliações físicas.',
      ],
    ),
    (
      'Quem tem acesso',
      [
        // `firestore.rules` — leitura de `members` por manager/instructor.
        'Dentro do estúdio: o Gestor e os instrutores. Nenhum outro aluno '
            'vê os teus dados.',
        // Vitrina: `tenants/{t}/public/` não tem dados pessoais.
        'Fora do estúdio: ninguém. A app tem um ecrã público com a morada, '
            'o horário e o mapa de aulas, mas esse ecrã não contém dados '
            'de pessoa nenhuma.',
        'Os dados são alojados na infraestrutura da Google (Firebase), em '
            'servidores na União Europeia, que atua como subcontratante do '
            'estúdio. Nada é vendido nem partilhado para publicidade.',
      ],
    ),
    (
      'Durante quanto tempo',
      [
        'Enquanto fores membro do estúdio, e depois disso enquanto for '
            'necessário para resolver qualquer questão pendente.',
        'Quando pedires o apagamento, os teus dados são eliminados — com '
            'uma exceção: os registos de pagamento ficam, sem o teu nome '
            'nem qualquer dado que te identifique, porque a lei obriga o '
            'estúdio a conservar a contabilidade.',
      ],
    ),
    (
      'Os teus direitos',
      [
        'Podes pedir uma **cópia** de tudo o que o estúdio tem sobre ti. '
            'Está na app, em "Os meus dados" — exporta um ficheiro, sem '
            'teres de pedir a ninguém.',
        'Podes pedir a **correção** do que estiver errado, e o **apagamento** '
            'dos teus dados. O apagamento pede-se ao estúdio, que confirma '
            'a tua identidade antes de o fazer — é uma ação sem volta, e '
            'não deve poder ser desencadeada por quem tenha apanhado o teu '
            'telemóvel destrancado.',
        'Podes **retirar** a autorização para as avaliações físicas a '
            'qualquer momento, no mesmo sítio onde a deste. As avaliações '
            'já feitas continuam guardadas até pedires que sejam apagadas.',
        'Podes ainda opor-te ao tratamento, pedir a sua limitação, e pedir '
            'os teus dados num formato que possas levar para outro lado.',
      ],
    ),
    (
      'Se achares que algo está mal',
      [
        'Fala primeiro com o estúdio $contacto — é quem responde pelos '
            'teus dados e quem os pode corrigir.',
        'Tens também o direito de apresentar reclamação à **Comissão '
            'Nacional de Proteção de Dados** (CNPD), a autoridade '
            'portuguesa de controlo, em www.cnpd.pt.',
      ],
    ),
    (
      'Alterações a esta política',
      [
        'Se o tratamento mudar — dados novos, finalidades novas, novos '
            'destinatários — esta política muda e a app volta a pedir-te '
            'que a leias e aceites. É por isso que ela tem um número de '
            'versão: o registo da tua aceitação guarda qual das versões '
            'te foi mostrada.',
      ],
    ),
  ];
}
