param(
    [Parameter(Mandatory)]
    [string] $InstallDirectory
)

$ErrorActionPreference = 'Stop'
$trustedSids = @(
    'S-1-5-18',
    'S-1-5-32-544',
    'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464'
)
$modifyMask = 0x500D0156
$replaceChildrenMask = 0x500C0040
$securitySections = [Security.AccessControl.AccessControlSections]::Owner -bor
    [Security.AccessControl.AccessControlSections]::Access

function Assert-ProtectedItem([IO.FileSystemInfo] $Item, [int] $UnsafeRights) {
    if ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Enlace encontrado: $($Item.FullName)"
    }

    $acl = $Item.GetAccessControl($securitySections)
    $descriptor = [Security.AccessControl.RawSecurityDescriptor]::new(
        $acl.GetSecurityDescriptorBinaryForm(), 0)
    if (($descriptor.Owner.Value -notin $trustedSids) -or ($null -eq $descriptor.DiscretionaryAcl)) {
        throw "Propietario o DACL sin proteger: $($Item.FullName)"
    }

    foreach ($ace in $descriptor.DiscretionaryAcl) {
        if ([int] $ace.AceFlags -band [int] [Security.AccessControl.AceFlags]::InheritOnly) {
            continue
        }
        if ($ace -isnot [Security.AccessControl.QualifiedAce]) {
            throw "Entrada de acceso desconocida: $($Item.FullName)"
        }
        if (($ace.AceQualifier -eq [Security.AccessControl.AceQualifier]::AccessAllowed) -and
            ($ace.SecurityIdentifier.Value -notin $trustedSids) -and ($ace.AccessMask -band $UnsafeRights)) {
            throw "Ruta modificable desde una cuenta sin privilegios: $($Item.FullName)"
        }
    }
}

function Assert-ProtectedTree([IO.DirectoryInfo] $Directory) {
    foreach ($item in $Directory.EnumerateFileSystemInfos()) {
        Assert-ProtectedItem $item $modifyMask
        if ($item -is [IO.DirectoryInfo]) {
            Assert-ProtectedTree $item
        }
    }
}

try {
    $install = [IO.DirectoryInfo]::new($InstallDirectory)
    if ([IO.DriveInfo]::new($install.Root.FullName).DriveType -ne [IO.DriveType]::Fixed) {
        throw 'La unidad debe ser local y fija para iniciar la tarea.'
    }
    $ancestors = [System.Collections.Generic.Stack[IO.DirectoryInfo]]::new()
    for ($parent = $install; $null -ne $parent; $parent = $parent.Parent) {
        $ancestors.Push($parent)
    }

    # La ACL de la unidad permite crear carpetas hermanas.
    Assert-ProtectedItem ($ancestors.Pop()) $replaceChildrenMask
    foreach ($parent in $ancestors) {
        Assert-ProtectedItem $parent $modifyMask
    }
    if (-not [IO.File]::Exists([IO.Path]::Combine($install.FullName, 'HwPulse.exe'))) {
        throw 'Falta HwPulse.exe en la carpeta de destino.'
    }
    Assert-ProtectedTree $install
    exit 0
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
