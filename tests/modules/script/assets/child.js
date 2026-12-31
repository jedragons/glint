export default {
    setup(entity) {
        entity.name = "child";
    },
    destroy(entity) {
        spawn().name = "finished";
    },
};
