@{
    ExcludeRules = @(
        'PSAvoidUsingWriteHost'                       # The installer talks to a person
        'PSUseShouldProcessForStateChangingFunctions' # -DryRun covers the whole script
        'PSAvoidUsingInvokeExpression'                # How mise, zoxide and Starship start
        'PSAvoidUsingPositionalParameters'            # Scoop and Git take them
        'PSUseSingularNouns'
    )
}
