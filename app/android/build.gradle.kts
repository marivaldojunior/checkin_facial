allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// Correção do tflite_flutter 0.12.1 com o AGP 9 (Fase 4, veja o ADR 0005).
//
// O plugin compila o Java com o alvo 11 e não aplica o Kotlin. Com
// `android.builtInKotlin=false`, o Flutter aplica o `kotlin-android` nos
// plugins sozinho (`FlutterPluginUtils.detectApplyingKotlinGradlePlugin`).
// Sem um `jvmTarget`, o Kotlin usa o JDK do Gradle (25), e a validação do
// Kotlin para o build: "Inconsistent JVM-target compatibility (11) e (25)".
//
// A correção iguala o Kotlin ao Java do próprio plugin (11). Alternativa
// descartada: `kotlin.jvm.target.validation.mode=warning` no
// gradle.properties. Ela vale para todos os módulos e esconde o mesmo erro
// em outros plugins. Remova este bloco quando o plugin declarar o alvo.
//
// Segunda armadilha, só no Windows: o código Kotlin do plugin fica no cache
// do pub (C:) e o build fica no projeto (D:). A compilação incremental do
// Kotlin grava caminhos relativos e falha com "this and base files have
// different roots" ("Could not close incremental caches"). O plugin tem 1
// arquivo Kotlin, então desligar o incremental só nele não custa nada.
// O `incremental = false` da tarefa não resolve: com o Build Tools API, o
// Kotlin lê a propriedade `kotlin.incremental` do projeto. Por isso ela vai
// no `extra` do módulo, antes de o plugin Kotlin ser aplicado.
// Alternativa descartada: `kotlin.incremental=false` no gradle.properties,
// que deixaria o Kotlin do `checkin_facial_native` mais lento a cada build.
subprojects {
    if (name == "tflite_flutter") {
        extra["kotlin.incremental"] = "false"
        tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
            compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11)
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
