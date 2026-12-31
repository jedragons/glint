export default {
    setup(entity) {
        entity.name = "actor";
        entity.child = spawn("/child.js");
    },
    update(entity) {
        entity.child.destroy();
        entity.name = "updated";
    },
};
